#!/usr/bin/env python3

import hashlib
import html
import json
import os
from datetime import datetime, timezone
from pathlib import Path
import tempfile
import threading
from urllib.error import HTTPError
from urllib.request import Request, urlopen

from job_state import queue_paused


CONFIG_FILE = Path("/home/ubuntu/.config/gomez-apk-webhook/secret.env")
STATE_DIRECTORY = Path("/home/ubuntu/.local/state/gomez-apk-webhook")
DASHBOARD_FILE = STATE_DIRECTORY / "telegram-dashboard.json"
DASHBOARD_LOCK = threading.Lock()


class TelegramError(RuntimeError):
    pass


def load_config():
    values = {}
    if CONFIG_FILE.exists():
        for line in CONFIG_FILE.read_text(encoding="utf-8").splitlines():
            key, separator, value = line.partition("=")
            if not separator:
                continue
            value = value.strip()
            if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
                value = value[1:-1]
            values[key.strip()] = value
    return {
        "token": values.get("TELEGRAM_BOT_TOKEN")
        or os.environ.get("TELEGRAM_BOT_TOKEN"),
        "chat_id": values.get("TELEGRAM_CHAT_ID")
        or os.environ.get("TELEGRAM_CHAT_ID"),
        "owner_id": values.get("TELEGRAM_OWNER_ID")
        or os.environ.get("TELEGRAM_OWNER_ID"),
        "webhook_secret": values.get("TELEGRAM_WEBHOOK_SECRET")
        or os.environ.get("TELEGRAM_WEBHOOK_SECRET"),
    }


def api_request(token, method, payload):
    request = Request(
        f"https://api.telegram.org/bot{token}/{method}",
        data=json.dumps(payload).encode("utf-8"),
        headers={"Content-Type": "application/json"},
        method="POST",
    )
    try:
        with urlopen(request, timeout=8) as response:
            result = json.load(response)
    except HTTPError as error:
        try:
            result = json.load(error)
        except Exception:
            raise TelegramError("Telegram API request failed") from None
    except Exception as error:
        raise TelegramError("Telegram API request failed") from error

    if not result.get("ok"):
        description = result.get("description", "Telegram API rejected request")
        if "message is not modified" in description.lower():
            return None
        raise TelegramError(description)
    return result.get("result")


def _short_commit(commit):
    return html.escape((commit or "unknown")[:8])


def _elapsed(started_at):
    if not started_at:
        return "—"
    try:
        start = datetime.fromisoformat(started_at)
        if start.tzinfo is None:
            start = start.replace(tzinfo=timezone.utc)
        seconds = max(0, int((datetime.now(timezone.utc) - start).total_seconds()))
    except (TypeError, ValueError):
        return "—"
    minutes, seconds = divmod(seconds, 60)
    hours, minutes = divmod(minutes, 60)
    return f"{hours:02}:{minutes:02}:{seconds:02}"


def render_dashboard(jobs):
    active = sorted(
        (job for job in jobs if job.get("status") == "running"),
        key=lambda job: job.get("started_at") or "",
    )
    waiting = sorted(
        (job for job in jobs if job.get("status") == "waiting"),
        key=lambda job: (job.get("queued_at") or "", job.get("id", "")),
    )
    terminal = sorted(
        (
            job
            for job in jobs
            if job.get("status")
            in {"succeeded", "failed", "canceled", "skipped"}
        ),
        key=lambda job: job.get("finished_at") or "",
        reverse=True,
    )

    lines = [
        "<b>Gomez APK · Build control</b>",
        f"Queue: <b>{'PAUSED' if queue_paused() else 'ACTIVE'}</b>",
        f"🟢 Running: <b>{len(active)}</b>   ⏳ Waiting: <b>{len(waiting)}</b>",
    ]
    keyboard = [
        [
            {"text": "📊 Status", "callback_data": "status"},
            {"text": "📋 Queue", "callback_data": "queue"},
        ],
        [
            {"text": "▶️ Build VPS local code", "callback_data": "build_local"},
            {
                "text": "▶️ Resume queue" if queue_paused() else "⏸ Pause queue",
                "callback_data": "resume" if queue_paused() else "pause",
            },
        ],
    ]

    if active:
        lines.append("")
        lines.append("<b>RUNNING</b>")
        for job in active:
            canceling = job.get("cancel_requested")
            status = "Stopping…" if canceling else html.escape(job.get("stage", "Running"))
            lines.extend(
                [
                    f"• <code>#{html.escape(job['id'])}</code> · "
                    f"Ref <code>{_short_commit(job.get('commit'))}</code>",
                    f"  {status} · {_elapsed(job.get('started_at'))}",
                    "  Source: VPS working tree",
                ]
            )
            if not canceling:
                keyboard.append(
                    [
                        {
                            "text": f"Cancel running #{job['id']}",
                            "callback_data": f"cancel:{job['id']}",
                        }
                    ]
                )

    if waiting:
        lines.append("")
        lines.append("<b>WAITING · FIFO</b>")
        for position, job in enumerate(waiting[:15], start=1):
            lines.append(
                f"{position}. <code>#{html.escape(job['id'])}</code> · "
                f"Ref <code>{_short_commit(job.get('commit'))}</code> · "
                f"VPS working tree"
            )
            keyboard.append(
                [
                    {
                        "text": f"Cancel waiting #{job['id']}",
                        "callback_data": f"cancel:{job['id']}",
                    }
                ]
            )
        keyboard.append(
            [{"text": "Cancel all waiting", "callback_data": "cancel_waiting"}]
        )

    recent = [job for job in terminal if job.get("status") != "canceled"][:5]
    canceled = [job for job in terminal if job.get("status") == "canceled"]
    if recent:
        lines.append("")
        lines.append("<b>RECENT</b>")
        for job in recent:
            labels = {
                "succeeded": "Complete",
                "failed": "Failed",
                "skipped": "Skipped",
            }
            lines.append(
                f"• {labels[job['status']]} · "
                f"<code>#{html.escape(job['id'])}</code> · "
                f"Ref <code>{_short_commit(job.get('commit'))}</code>"
            )
            if job["status"] == "succeeded" and job.get("artifact"):
                lines.append(
                    f"  APK: <code>{html.escape(Path(job['artifact']).name)}</code>"
                )
            elif job["status"] == "failed":
                lines.append(f"  {html.escape(job.get('stage', ''))}")
                keyboard.append(
                    [
                        {
                            "text": f"Retry failed #{job['id']}",
                            "callback_data": f"retry:{job['id']}",
                        }
                    ]
                )

    if canceled:
        lines.append("")
        lines.append("<b>CANCELED · RESTARTABLE</b>")
        for job in canceled[:8]:
            lines.append(
                f"• <code>#{html.escape(job['id'])}</code> · "
                f"<code>{_short_commit(job.get('commit'))}</code>"
            )
            keyboard.append(
                [
                    {
                        "text": f"Restart #{job['id']}",
                        "callback_data": f"retry:{job['id']}",
                    }
                ]
            )
        if len(canceled) > 8:
            lines.append(f"…and {len(canceled) - 8} more canceled build(s)")

    if not active and not waiting and not recent and not canceled:
        lines.append("")
        lines.append("No builds are running or waiting.")
    lines.extend(
        [
            "",
            "<i>GitHub pushes trigger jobs; builds use the current VPS working tree.</i>",
            "<i>Canceling the running build starts the oldest waiting build next.</i>",
        ]
    )
    keyboard.append([{"text": "Refresh", "callback_data": "refresh"}])
    return "\n".join(lines), {"inline_keyboard": keyboard}


def _read_dashboard_state():
    try:
        return json.loads(DASHBOARD_FILE.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return {}


def _write_dashboard_state(state):
    STATE_DIRECTORY.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(
        mode="w", encoding="utf-8", dir=STATE_DIRECTORY, delete=False
    ) as state_file:
        json.dump(state, state_file, separators=(",", ":"))
        state_file.write("\n")
        temporary_path = Path(state_file.name)
    os.chmod(temporary_path, 0o600)
    os.replace(temporary_path, DASHBOARD_FILE)


def update_dashboard(jobs):
    with DASHBOARD_LOCK:
        _update_dashboard(jobs)


def _update_dashboard(jobs):
    config = load_config()
    if not config["token"] or not config["chat_id"]:
        raise TelegramError("Telegram bot token or destination chat ID is not configured")

    text, keyboard = render_dashboard(jobs)
    digest = hashlib.sha256(
        (text + json.dumps(keyboard, sort_keys=True)).encode("utf-8")
    ).hexdigest()
    state = _read_dashboard_state()
    if state.get("digest") == digest:
        return

    payload = {
        "chat_id": config["chat_id"],
        "text": text,
        "parse_mode": "HTML",
        "disable_web_page_preview": True,
        "reply_markup": keyboard,
    }
    if state.get("message_id"):
        payload["message_id"] = state["message_id"]
        try:
            api_request(config["token"], "editMessageText", payload)
        except TelegramError as error:
            description = str(error).lower()
            if not any(
                phrase in description
                for phrase in ("message to edit not found", "message can't be edited")
            ):
                raise
            result = api_request(
                config["token"],
                "sendMessage",
                {key: value for key, value in payload.items() if key != "message_id"},
            )
            state["message_id"] = result["message_id"]
    else:
        result = api_request(config["token"], "sendMessage", payload)
        state["message_id"] = result["message_id"]

    state["digest"] = digest
    _write_dashboard_state(state)


def answer_callback(callback_id, text):
    config = load_config()
    if not config["token"]:
        raise TelegramError("Telegram bot token is not configured")
    api_request(
        config["token"],
        "answerCallbackQuery",
        {"callback_query_id": callback_id, "text": text, "show_alert": False},
    )


def send_message(text):
    send_chat_message(text)


def menu_keyboard(waiting_count=0):
    rows = [
        [{"text": "📊 Status"}, {"text": "📋 Queue"}],
        [{"text": "▶️ Build local code"}, {"text": "🛑 Cancel running"}],
        [
            {"text": "▶️ Resume queue"}
            if queue_paused()
            else {"text": "⏸ Pause queue"},
            {"text": "♻️ Retry failed"},
        ],
        [{"text": "♻️ Retry failed"}, {"text": "ℹ️ Help"}],
    ]
    if waiting_count:
        rows.insert(2, [{"text": "🧹 Cancel all waiting"}])
    return {
        "keyboard": rows,
        "resize_keyboard": True,
        "is_persistent": True,
        "input_field_placeholder": "Choose a CI action",
    }


def send_chat_message(text, reply_markup=None):
    config = load_config()
    if not config["token"] or not config["chat_id"]:
        raise TelegramError("Telegram bot token or destination chat ID is not configured")
    payload = {
        "chat_id": config["chat_id"],
        "text": text,
        "parse_mode": "HTML",
        "disable_web_page_preview": True,
    }
    if reply_markup:
        payload["reply_markup"] = reply_markup
    api_request(
        config["token"],
        "sendMessage",
        payload,
    )
