#!/usr/bin/env python3

import html
import json
import os
from pathlib import Path
import sys
import tempfile
import time
from urllib.error import HTTPError
from urllib.request import Request, urlopen


CONFIG_FILE = Path("/home/ubuntu/.config/gomez-apk-webhook/secret.env")
STATE_DIRECTORY = Path("/home/ubuntu/.local/state/gomez-apk-webhook")
STAGES = {
    "queued": ("Queued", 0),
    "fetching": ("Fetching main", 1),
    "resolving": ("Resolving dependencies", 2),
    "building": ("Building release APK", 3),
    "packaging": ("Packaging APK", 4),
    "success": ("Build complete", 5),
    "failed": ("Build failed", None),
    "skipped": ("Already built; skipped", None),
}


def read_config():
    values = {}
    try:
        lines = CONFIG_FILE.read_text(encoding="utf-8").splitlines()
    except OSError as error:
        raise RuntimeError("Telegram configuration file is unavailable") from error

    for line in lines:
        key, separator, value = line.partition("=")
        if not separator:
            continue
        value = value.strip()
        if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
            value = value[1:-1]
        values[key.strip()] = value

    token = values.get("TELEGRAM_BOT_TOKEN") or os.environ.get(
        "TELEGRAM_BOT_TOKEN"
    )
    chat_id = values.get("TELEGRAM_CHAT_ID") or os.environ.get("TELEGRAM_CHAT_ID")
    if not token or not chat_id:
        raise RuntimeError("Telegram bot token or destination chat ID is not configured")
    return token, chat_id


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
            raise RuntimeError("Telegram API request failed") from None
    except Exception as error:
        raise RuntimeError("Telegram API request failed") from error

    if not result.get("ok"):
        description = result.get("description", "request rejected")
        if method == "editMessageText" and description == "message is not modified":
            return {}
        raise RuntimeError(f"Telegram API rejected the request: {description}")
    return result.get("result", {})


def format_elapsed(started_at):
    seconds = max(0, int(time.time()) - int(started_at))
    minutes, seconds = divmod(seconds, 60)
    hours, minutes = divmod(minutes, 60)
    return f"{hours:02}:{minutes:02}:{seconds:02}"


def render_message(stage, commit, started_at, artifact, log_path):
    label, step = STAGES[stage]
    lines = [
        "<b>Gomez · Android release</b>",
        f"<b>Status:</b> {html.escape(label)}",
    ]
    if step is not None:
        lines.append(f"<b>Stage:</b> {step} / 5")
    if commit and commit != "pending":
        lines.append(f"<b>Commit:</b> <code>{html.escape(commit[:12])}</code>")
    lines.append(f"<b>Elapsed:</b> <code>{format_elapsed(started_at)}</code>")
    if artifact:
        lines.append(f"<b>APK:</b> <code>{html.escape(artifact)}</code>")
    if stage == "failed" and log_path:
        lines.append(f"<b>Build log:</b> <code>{html.escape(log_path)}</code>")
    return "\n".join(lines)


def save_message_id(path, message_id):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(
        mode="w", encoding="utf-8", dir=path.parent, delete=False
    ) as state_file:
        state_file.write(str(message_id))
        temporary_path = Path(state_file.name)
    os.chmod(temporary_path, 0o600)
    os.replace(temporary_path, path)


def main():
    if len(sys.argv) != 7:
        raise SystemExit(
            "Usage: telegram_notifier.py STAGE COMMIT STARTED_AT BUILD_ID APK LOG"
        )

    stage, commit, started_at, build_id, artifact, log_path = sys.argv[1:]
    if stage not in STAGES:
        raise SystemExit(f"Unknown build stage: {stage}")

    token, chat_id = read_config()
    state_path = STATE_DIRECTORY / f"telegram-{build_id}.message"
    text = render_message(stage, commit, started_at, artifact, log_path)
    message_id = state_path.read_text().strip() if state_path.exists() else ""

    if message_id:
        api_request(
            token,
            "editMessageText",
            {
                "chat_id": chat_id,
                "message_id": int(message_id),
                "text": text,
                "parse_mode": "HTML",
                "disable_web_page_preview": True,
            },
        )
    else:
        result = api_request(
            token,
            "sendMessage",
            {
                "chat_id": chat_id,
                "text": text,
                "parse_mode": "HTML",
                "disable_web_page_preview": True,
            },
        )
        save_message_id(state_path, result["message_id"])


if __name__ == "__main__":
    try:
        main()
    except Exception as error:
        print(f"Telegram status update failed: {error}", file=sys.stderr)
        raise SystemExit(1)
