#!/usr/bin/env python3

import hashlib
import hmac
import fcntl
import html
import json
import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import re
import signal
import subprocess
import threading
import time
from datetime import datetime, timezone

from job_state import (
    TERMINAL_STATES,
    claim_next_job,
    enqueue_job,
    finish_job,
    get_job,
    queue_paused,
    read_jobs,
    request_cancel,
    set_queue_paused,
    update_job,
)
from telegram_notifier import (
    TelegramError,
    answer_callback,
    load_config,
    menu_keyboard,
    send_chat_message,
    update_dashboard,
)


HOST = "127.0.0.1"
PORT = 8765
EXPECTED_REPOSITORY = "x6455/Gomez-"
BUILD_SCRIPT = Path("/home/ubuntu/Gomez-/scripts/local_ci/build_release_apk.sh")
REPOSITORY_PATH = Path("/home/ubuntu/Gomez-")
LOG_DIRECTORY = Path("/home/ubuntu/.local/state/gomez-apk-webhook")
STATE_DIRECTORY = LOG_DIRECTORY
SECRET_FILE = Path("/home/ubuntu/.config/gomez-apk-webhook/secret.env")
MAX_BODY_SIZE = 1024 * 1024
BUILD_LOCK_FILE = STATE_DIRECTORY / "build.lock"
DOWNLOADS_DIRECTORY = Path("/home/ubuntu/Downloads")
LAST_SUCCESSFUL_COMMIT = STATE_DIRECTORY / "last-successful-commit"


def load_secret(name):
    value = os.environ.get(name)
    if value:
        return value

    try:
        lines = SECRET_FILE.read_text(encoding="utf-8").splitlines()
    except OSError:
        return ""

    for line in lines:
        key, separator, value = line.partition("=")
        if separator and key.strip() == name:
            value = value.strip()
            if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
                value = value[1:-1]
            return value
    return ""


def _elapsed(started_at, finished_at=None):
    if not started_at:
        return "—"
    try:
        start = datetime.fromisoformat(started_at)
        end = datetime.fromisoformat(finished_at) if finished_at else datetime.now(
            timezone.utc
        )
        if start.tzinfo is None:
            start = start.replace(tzinfo=timezone.utc)
        if end.tzinfo is None:
            end = end.replace(tzinfo=timezone.utc)
        seconds = max(0, int((end - start).total_seconds()))
    except (TypeError, ValueError):
        return "—"
    minutes, seconds = divmod(seconds, 60)
    hours, minutes = divmod(minutes, 60)
    return f"{hours:02}:{minutes:02}:{seconds:02}"


def _short_time(value):
    if not value:
        return "—"
    try:
        return datetime.fromisoformat(value).astimezone().strftime("%b %d %H:%M")
    except (TypeError, ValueError):
        return "—"


def format_ci_status(jobs, queue_only=False):
    running = [job for job in jobs if job.get("status") == "running"]
    waiting = sorted(
        (job for job in jobs if job.get("status") == "waiting"),
        key=lambda job: (job.get("queued_at") or "", job.get("id", "")),
    )
    terminal = sorted(
        (job for job in jobs if job.get("status") in TERMINAL_STATES),
        key=lambda job: job.get("finished_at") or "",
        reverse=True,
    )
    paused = queue_paused()
    def commit_label(job):
        commit = job.get("commit", "")
        return "latest main · resolving" if commit == "latest" else commit[:12]

    lines = [
        "<b>Gomez APK · CI status</b>",
        f"Queue: <b>{'PAUSED' if paused else 'ACTIVE'}</b>",
        f"Running: <b>{len(running)}</b> · Waiting: <b>{len(waiting)}</b>",
    ]

    if running:
        lines.extend(["", "<b>RUNNING</b>"])
        for job in running:
            lines.extend(
                [
                    f"• <code>#{html.escape(job['id'])}</code> · "
                    f"<code>{html.escape(commit_label(job))}</code>",
                    f"  Stage: {html.escape(job.get('stage', ''))}",
                    f"  Elapsed: {_elapsed(job.get('started_at'))} · "
                    f"Started: {_short_time(job.get('started_at'))}",
                    f"  Source: {html.escape(job.get('source', 'push'))}",
                ]
            )

    if waiting:
        lines.extend(["", "<b>WAITING · FIFO</b>"])
        for index, job in enumerate(waiting[:15], start=1):
            lines.append(
                f"{index}. <code>#{html.escape(job['id'])}</code> · "
                f"<code>{html.escape(commit_label(job))}</code> · "
                f"{_short_time(job.get('queued_at'))} · "
                f"{html.escape(job.get('source', 'push'))}"
            )
        if len(waiting) > 15:
            lines.append(f"…and {len(waiting) - 15} more waiting build(s)")
    elif not running:
        lines.extend(["", "No builds are running or waiting."])

    if not queue_only and terminal:
        lines.extend(["", "<b>RECENT BUILDS</b>"])
        for job in terminal[:6]:
            status = {
                "succeeded": "✅ Complete",
                "failed": "❌ Failed",
                "canceled": "⛔ Canceled",
                "skipped": "⏭ Skipped",
            }.get(job.get("status"), job.get("status", "Unknown"))
            duration = _elapsed(job.get("started_at"), job.get("finished_at"))
            lines.append(
                f"• {status} · <code>#{html.escape(job['id'])}</code> · "
                f"<code>{html.escape(commit_label(job))}</code> · "
                f"{duration}"
            )
            if job.get("status") == "failed":
                lines.append(f"  {html.escape(job.get('stage', ''))}")
            if job.get("artifact"):
                lines.append(
                    f"  APK: <code>{html.escape(Path(job['artifact']).name)}</code>"
                )

    if not terminal and LAST_SUCCESSFUL_COMMIT.is_file():
        try:
            previous_commit = LAST_SUCCESSFUL_COMMIT.read_text().strip()
            lines.extend(
                [
                    "",
                    "<b>LAST SUCCESSFUL BUILD</b>",
                    f"Commit: <code>{html.escape(previous_commit[:12])}</code>",
                ]
            )
        except OSError:
            lines.extend(["", "Last successful commit: unavailable"])
    lines.extend(["", "<i>Select a menu action below to manage CI.</i>"])
    return "\n".join(lines)


def register_bot_commands():
    config = load_config()
    if not config["token"]:
        return
    try:
        from telegram_notifier import api_request

        api_request(
            config["token"],
            "setMyCommands",
            {
                "commands": [
                    {"command": "start", "description": "Open the CI control menu"},
                    {"command": "status", "description": "Show current and recent builds"},
                    {"command": "queue", "description": "Show waiting builds"},
                    {"command": "build", "description": "Build latest main"},
                    {"command": "cancel", "description": "Cancel the running build"},
                    {"command": "cancelall", "description": "Cancel all waiting builds"},
                    {"command": "pause", "description": "Pause queued builds"},
                    {"command": "resume", "description": "Resume the build queue"},
                    {"command": "retry", "description": "Retry the latest failed build"},
                    {"command": "help", "description": "Show CI controls"},
                ]
            },
        )
    except TelegramError as error:
        print(f"Could not register Telegram commands: {error}", flush=True)


def _process_group_exists(process_group):
    if not process_group:
        return False
    try:
        os.killpg(int(process_group), 0)
    except ProcessLookupError:
        return False
    except PermissionError:
        return True
    return True


class BuildWorker:
    def __init__(self):
        self.wake = threading.Event()
        self.thread = threading.Thread(
            target=self._run, name="gomez-build-worker", daemon=True
        )
        self._last_dashboard_state = None
        self._dashboard_error_state = None

    def start(self):
        self.thread.start()

    def notify(self):
        self.wake.set()

    def refresh_dashboard(self, force=False):
        jobs = read_jobs()
        fingerprint = json.dumps(
            {"jobs": jobs, "paused": queue_paused()},
            sort_keys=True,
            separators=(",", ":"),
        )
        if not force and fingerprint == self._last_dashboard_state:
            return
        self._last_dashboard_state = fingerprint
        try:
            update_dashboard(jobs)
            self._dashboard_error_state = None
        except TelegramError as error:
            if fingerprint != self._dashboard_error_state:
                print(f"Telegram dashboard update failed: {error}", flush=True)
                self._dashboard_error_state = fingerprint

    def cancel(self, job_id):
        job, outcome = request_cancel(job_id)
        if not job:
            return "Build not found."
        if outcome == "canceled_waiting":
            self.notify()
            return "Waiting build canceled."
        if outcome == "cancel_requested":
            self.notify()
            return "Stopping build. The oldest waiting build will start next."
        if outcome == "already_canceling":
            return "Cancellation is already in progress."
        return f"Build is already {job['status']}."

    def cancel_running(self):
        running = next(
            (job for job in read_jobs() if job.get("status") == "running"),
            None,
        )
        if not running:
            return "There is no running build to cancel."
        return self.cancel(running["id"])

    def cancel_waiting(self):
        waiting = [job for job in read_jobs() if job.get("status") == "waiting"]
        canceled_count = 0
        for job in waiting:
            _, outcome = request_cancel(job["id"])
            if outcome == "canceled_waiting":
                canceled_count += 1
        self.notify()
        return f"Canceled {canceled_count} waiting build(s)."

    def pause(self):
        if queue_paused():
            return "The queue is already paused. The running build, if any, continues."
        set_queue_paused(True)
        self.notify()
        return "Queue paused. Running builds continue; new builds will wait."

    def resume(self):
        if not queue_paused():
            return "The queue is already running."
        set_queue_paused(False)
        self.notify()
        return "Queue resumed. The oldest waiting build will start next."

    def build_latest(self):
        job, created = enqueue_job("latest", source="manual")
        if not created:
            return f"Latest main build already queued as #{job['id']}."
        self.notify()
        if queue_paused():
            return f"Latest main build queued as #{job['id']}; queue is paused."
        return f"Latest main build queued as #{job['id']}."

    def _resolve_latest_commit(self, job):
        try:
            subprocess.run(
                [
                    "git",
                    "-C",
                    str(REPOSITORY_PATH),
                    "fetch",
                    "--no-tags",
                    "origin",
                    "refs/heads/main",
                ],
                check=True,
                stdout=subprocess.DEVNULL,
                stderr=subprocess.PIPE,
                timeout=60,
            )
            result = subprocess.run(
                ["git", "-C", str(REPOSITORY_PATH), "rev-parse", "FETCH_HEAD"],
                check=True,
                capture_output=True,
                text=True,
                timeout=5,
            )
        except (OSError, subprocess.SubprocessError) as error:
            print(f"Could not resolve latest main for manual build: {error}", flush=True)
            finish_job(
                job["id"],
                "failed",
                stage="Could not fetch latest main; see listener log",
            )
            return None

        commit = result.stdout.strip()
        if not re.fullmatch(r"[0-9a-f]{40}", commit):
            finish_job(job["id"], "failed", stage="Invalid origin/main commit")
            return None
        update_job(job["id"], commit=commit, stage="Preparing latest main")
        return commit

    def retry_latest_failed(self, callback_key):
        retryable = sorted(
            (
                job
                for job in read_jobs()
                if job.get("status") in {"failed", "canceled"}
            ),
            key=lambda job: job.get("finished_at") or "",
            reverse=True,
        )
        if not retryable:
            return "There are no failed or canceled builds to retry."
        return self.retry(retryable[0]["id"], callback_key)[1]

    def retry(self, job_id, callback_key):
        job = get_job(job_id)
        if not job:
            return None, "Build not found."
        if job["status"] not in {"failed", "canceled"}:
            return None, "Only failed or canceled builds can be retried."
        retried_job, created = enqueue_job(
            job["commit"],
            source="retry",
            retry_of=job_id,
            callback_key=callback_key,
        )
        self.notify()
        if not created:
            return retried_job, f"Retry already queued as #{retried_job['id']}."
        if queue_paused():
            return retried_job, f"Retry #{retried_job['id']} queued; queue is paused."
        return retried_job, f"Retry queued as #{retried_job['id']}."

    def restart(self, job_id, callback_key):
        return self.retry(job_id, callback_key)

    def _recover_running_jobs(self):
        for job in read_jobs():
            if job.get("status") != "running":
                continue
            if not job.get("process_group"):
                finish_job(
                    job["id"],
                    "failed",
                    stage="Worker restarted before build process was recorded",
                )

    def _run(self):
        self._recover_running_jobs()
        self.refresh_dashboard()

        while True:
            running = next(
                (job for job in read_jobs() if job.get("status") == "running"),
                None,
            )
            if running:
                self._monitor(running["id"], process=None)
                self.refresh_dashboard()
                continue

            if queue_paused():
                self.wake.wait()
                self.wake.clear()
                self.refresh_dashboard()
                continue

            if not any(job.get("status") == "waiting" for job in read_jobs()):
                self.wake.wait()
                self.wake.clear()
                self.refresh_dashboard()
                continue

            try:
                STATE_DIRECTORY.mkdir(mode=0o700, parents=True, exist_ok=True)
                with BUILD_LOCK_FILE.open("a+") as build_lock:
                    fcntl.flock(build_lock, fcntl.LOCK_EX)
                    job = claim_next_job()
                    if job:
                        self._start_and_monitor(job, build_lock.fileno())
            except Exception as error:
                print(f"Build queue worker error: {error}", flush=True)
                time.sleep(2)
            self.refresh_dashboard()

    def _start_and_monitor(self, job, build_lock_fd):
        if job.get("commit") == "latest":
            update_job(job["id"], stage="Fetching latest main")
            commit = self._resolve_latest_commit(job)
            self.refresh_dashboard()
            if not commit:
                return
            job = get_job(job["id"])
            if not job:
                return
            if job.get("cancel_requested"):
                finish_job(job["id"], "canceled", stage="Canceled before build start")
                return

        log_path = Path(job["log_path"])
        log_path.parent.mkdir(mode=0o700, parents=True, exist_ok=True)
        environment = os.environ.copy()
        for secret_name in (
            "GITHUB_WEBHOOK_SECRET",
            "TELEGRAM_BOT_TOKEN",
            "TELEGRAM_CHAT_ID",
            "TELEGRAM_OWNER_ID",
            "TELEGRAM_WEBHOOK_SECRET",
        ):
            environment.pop(secret_name, None)
        environment["GOMEZ_BUILD_LOG_PATH"] = str(log_path)
        try:
            current_job = get_job(job["id"])
            if not current_job:
                return
            if current_job.get("cancel_requested"):
                finish_job(job["id"], "canceled", stage="Canceled before build start")
                self.refresh_dashboard()
                return
            log_fd = os.open(log_path, os.O_CREAT | os.O_WRONLY | os.O_APPEND, 0o600)
            with os.fdopen(log_fd, "ab") as build_log:
                process = subprocess.Popen(
                    [
                        "/bin/bash",
                        str(BUILD_SCRIPT),
                        job["id"],
                        job["commit"],
                        job.get("source", "push"),
                    ],
                    stdin=subprocess.DEVNULL,
                    stdout=build_log,
                    stderr=subprocess.STDOUT,
                    start_new_session=True,
                    pass_fds=(build_lock_fd,),
                    env=environment,
                )
            update_job(
                job["id"],
                pid=process.pid,
                process_group=process.pid,
            )
        except OSError as error:
            finish_job(job["id"], "failed", stage=f"Could not start build: {error}")
            self.refresh_dashboard()
            return

        self._monitor(job["id"], process)

    def _monitor(self, job_id, process):
        termination_sent = False
        kill_deadline = None
        last_job_state = None
        last_dashboard_update = 0.0

        while True:
            job = get_job(job_id)
            if not job:
                return
            if job.get("status") in {"succeeded", "failed", "canceled", "skipped"}:
                return

            process_group = job.get("process_group")
            if job.get("cancel_requested") and not termination_sent:
                if process_group:
                    try:
                        os.killpg(int(process_group), signal.SIGTERM)
                    except ProcessLookupError:
                        pass
                termination_sent = True
                kill_deadline = time.monotonic() + 10

            if termination_sent and kill_deadline and time.monotonic() >= kill_deadline:
                if _process_group_exists(process_group):
                    try:
                        os.killpg(int(process_group), signal.SIGKILL)
                    except ProcessLookupError:
                        pass
                kill_deadline = None

            if process is not None:
                return_code = process.poll()
                process_finished = return_code is not None
            else:
                return_code = None
                process_finished = not _process_group_exists(process_group)

            if process_finished:
                final_job = get_job(job_id)
                if final_job and final_job.get("status") == "running":
                    if final_job.get("cancel_requested"):
                        finish_job(
                            job_id, "canceled", stage="Canceled by user"
                        )
                    elif return_code == 0:
                        finish_job(job_id, "succeeded", stage="Build complete")
                    else:
                        finish_job(job_id, "failed", stage="Build process stopped")
                return

            state = (job.get("status"), job.get("stage"), job.get("cancel_requested"))
            now = time.monotonic()
            if state != last_job_state or now - last_dashboard_update >= 30:
                self.refresh_dashboard()
                last_job_state = state
                last_dashboard_update = now
            self.wake.wait(1)
            self.wake.clear()


class WebhookHandler(BaseHTTPRequestHandler):
    server_version = "GomezWebhook"
    sys_version = ""

    def _respond(self, status, message):
        body = message.encode("utf-8")
        self.send_response(status)
        self.send_header("Content-Type", "text/plain; charset=utf-8")
        self.send_header("Content-Length", str(len(body)))
        self.end_headers()
        self.wfile.write(body)

    def _read_json_body(self):
        try:
            body_size = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            self._respond(400, "Invalid content length")
            return None
        if body_size <= 0 or body_size > MAX_BODY_SIZE:
            self._respond(413, "Invalid payload size")
            return None
        try:
            payload = json.loads(self.rfile.read(body_size))
        except (json.JSONDecodeError, UnicodeDecodeError):
            self._respond(400, "Invalid JSON")
            return None
        if not isinstance(payload, dict):
            self._respond(400, "Invalid payload")
            return None
        return payload

    def do_POST(self):
        if self.path == "/telegram-webhook":
            self._handle_telegram()
            return
        if self.path != "/github-webhook":
            self._respond(404, "Not found")
            return

        payload_bytes = self._read_raw_body()
        if payload_bytes is None:
            return
        signature = self.headers.get("X-Hub-Signature-256", "")
        expected_signature = "sha256=" + hmac.new(
            self.server.webhook_secret.encode("utf-8"),
            payload_bytes,
            hashlib.sha256,
        ).hexdigest()
        if not self.server.webhook_secret or not hmac.compare_digest(
            signature, expected_signature
        ):
            self._respond(401, "Invalid signature")
            return

        event = self.headers.get("X-GitHub-Event", "")
        if event == "ping":
            self._respond(200, "Webhook configured")
            return
        if event != "push":
            self._respond(202, "Event ignored")
            return

        try:
            payload = json.loads(payload_bytes)
        except (json.JSONDecodeError, UnicodeDecodeError):
            self._respond(400, "Invalid JSON")
            return
        if not isinstance(payload, dict):
            self._respond(400, "Invalid payload")
            return
        repository_data = payload.get("repository")
        repository = (
            repository_data.get("full_name")
            if isinstance(repository_data, dict)
            else None
        )
        if repository != EXPECTED_REPOSITORY:
            self._respond(202, "Repository ignored")
            return
        if payload.get("ref") != "refs/heads/main" or payload.get("deleted"):
            self._respond(202, "Only pushes to main trigger builds")
            return

        commit = payload.get("after", "")
        if not re.fullmatch(r"[0-9a-f]{40}", commit):
            self._respond(400, "Invalid commit SHA")
            return

        job, created = enqueue_job(commit)
        if created:
            self.server.build_worker.notify()
            self._respond(202, f"Build queued as #{job['id']}")
        else:
            self._respond(202, f"Build already queued or complete as #{job['id']}")

    def _read_raw_body(self):
        try:
            body_size = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            self._respond(400, "Invalid content length")
            return None
        if body_size <= 0 or body_size > MAX_BODY_SIZE:
            self._respond(413, "Invalid payload size")
            return None
        return self.rfile.read(body_size)

    def _handle_telegram(self):
        secret = self.server.telegram_webhook_secret
        supplied_secret = self.headers.get(
            "X-Telegram-Bot-Api-Secret-Token", ""
        )
        if not secret or not hmac.compare_digest(supplied_secret, secret):
            self._respond(401, "Invalid Telegram webhook secret")
            return

        payload = self._read_json_body()
        if payload is None:
            return
        try:
            self._process_telegram_update(payload)
        except Exception as error:
            print(f"Telegram update processing failed: {error}", flush=True)
        self._respond(200, "ok")

    def _process_telegram_update(self, payload):
        config = load_config()
        if not config["chat_id"] or not config["owner_id"]:
            return

        callback = payload.get("callback_query")
        if isinstance(callback, dict):
            message = callback.get("message") or {}
            chat = message.get("chat") or {}
            sender = callback.get("from") or {}
            if str(chat.get("id")) != str(config["chat_id"]) or str(
                sender.get("id")
            ) != str(config["owner_id"]):
                answer_callback(callback.get("id", ""), "Not authorized.")
                return
            self._process_callback(callback)
            return

        message = payload.get("message")
        if not isinstance(message, dict):
            return
        chat = message.get("chat") or {}
        sender = message.get("from") or {}
        if str(chat.get("id")) != str(config["chat_id"]) or str(
            sender.get("id")
        ) != str(config["owner_id"]):
            return
        message_text = (message.get("text") or "").strip()
        if not message_text:
            return
        menu_action = {
            "📊 status": "/status",
            "📋 queue": "/queue",
            "▶️ build latest": "/build",
            "🛑 cancel running": "/cancel",
            "🧹 cancel all waiting": "/cancelall",
            "⏸ pause queue": "/pause",
            "▶️ resume queue": "/resume",
            "♻️ retry failed": "/retry",
            "ℹ️ help": "/help",
        }.get(message_text.casefold())
        if menu_action:
            command = menu_action
        elif message_text.startswith("/"):
            command = message_text.split(maxsplit=1)[0].lower().split("@", maxsplit=1)[0]
        else:
            command = message_text.casefold()

        try:
            response = self._run_bot_command(command)
            send_chat_message(
                response,
                reply_markup=menu_keyboard(
                    sum(job.get("status") == "waiting" for job in read_jobs())
                ),
            )
        except Exception as error:
            print(f"Telegram command failed: {error}", flush=True)
            try:
                send_chat_message(
                    "That CI action failed. Check the VPS listener log, then try "
                    "again.",
                    reply_markup=menu_keyboard(
                        sum(job.get("status") == "waiting" for job in read_jobs())
                    ),
                )
            except TelegramError as send_error:
                print(f"Could not report Telegram command failure: {send_error}", flush=True)

    def _run_bot_command(self, command):
        worker = self.server.build_worker
        jobs = read_jobs()
        if command in {"/start", "/status"}:
            worker.refresh_dashboard(force=True)
            return format_ci_status(jobs)
        if command == "/queue":
            return format_ci_status(jobs, queue_only=True)
        if command == "/build":
            return worker.build_latest()
        if command == "/cancel":
            return worker.cancel_running()
        if command == "/cancelall":
            return worker.cancel_waiting()
        if command == "/pause":
            return worker.pause()
        if command == "/resume":
            return worker.resume()
        if command == "/retry":
            return worker.retry_latest_failed("command-" + str(time.time_ns()))
        if command == "/help":
            return (
                "<b>Gomez APK · CI controls</b>\n\n"
                "📊 <b>Status</b> — running stage, elapsed time, queue, and recent results\n"
                "📋 <b>Queue</b> — waiting builds in FIFO order\n"
                "▶️ <b>Build latest</b> — queue the current origin/main commit\n"
                "🛑 <b>Cancel running</b> — stop the active build; next waiter starts\n"
                "🧹 <b>Cancel all waiting</b> — remove all queued builds\n"
                "⏸ <b>Pause queue</b> — let the running build finish, hold queued work\n"
                "▶️ <b>Resume queue</b> — continue with the oldest waiting build\n"
                "♻️ <b>Retry failed</b> — queue the latest failed/canceled commit again\n\n"
                "Slash commands: /status, /queue, /build, /cancel, /cancelall, "
                "/pause, /resume, /retry, /help."
            )
        return "I didn’t recognize that. Send /help to see the CI menu."

    def _process_callback(self, callback):
        callback_id = callback.get("id", "")
        data = callback.get("data", "")
        if data in {"refresh", "status", "queue"}:
            answer_callback(callback_id, "Updated.")
            if data == "refresh":
                self.server.build_worker.refresh_dashboard(force=True)
            else:
                text = format_ci_status(read_jobs(), queue_only=data == "queue")
                send_chat_message(
                    text,
                    reply_markup=menu_keyboard(
                        sum(job.get("status") == "waiting" for job in read_jobs())
                    ),
                )
            return

        actions = {
            "build_latest": self.server.build_worker.build_latest,
            "pause": self.server.build_worker.pause,
            "resume": self.server.build_worker.resume,
            "cancel_waiting": self.server.build_worker.cancel_waiting,
            "retry_latest": lambda: self.server.build_worker.retry_latest_failed(
                callback_id
            ),
        }
        if data in actions:
            answer_callback(callback_id, "Processing…")
            result = actions[data]()
            self.server.build_worker.refresh_dashboard(force=True)
            send_chat_message(
                html.escape(result),
                reply_markup=menu_keyboard(
                    sum(job.get("status") == "waiting" for job in read_jobs())
                ),
            )
            return

        action, separator, job_id = data.partition(":")
        if not separator or not re.fullmatch(r"[0-9a-f]{8}", job_id):
            answer_callback(callback_id, "Invalid build action.")
            return

        if action == "cancel":
            message = self.server.build_worker.cancel(job_id)
            answer_callback(callback_id, message)
            self.server.build_worker.refresh_dashboard(force=True)
        elif action in {"restart", "retry"}:
            _, message = self.server.build_worker.retry(job_id, callback_id)
            answer_callback(callback_id, message)
            self.server.build_worker.refresh_dashboard(force=True)
        else:
            answer_callback(callback_id, "Unknown build action.")

    def log_message(self, format_string, *args):
        super().log_message(format_string, *args)


def main():
    github_secret = load_secret("GITHUB_WEBHOOK_SECRET")
    if not github_secret:
        raise SystemExit(f"GitHub webhook secret is not configured in {SECRET_FILE}")
    if not BUILD_SCRIPT.is_file():
        raise SystemExit(f"Build script not found: {BUILD_SCRIPT}")

    STATE_DIRECTORY.mkdir(mode=0o700, parents=True, exist_ok=True)
    server = ThreadingHTTPServer((HOST, PORT), WebhookHandler)
    server.webhook_secret = github_secret
    server.telegram_webhook_secret = load_secret("TELEGRAM_WEBHOOK_SECRET")
    server.build_worker = BuildWorker()
    server.build_worker.start()
    register_bot_commands()
    print(f"Listening on http://{HOST}:{PORT}/github-webhook", flush=True)
    telegram_state = (
        "enabled" if server.telegram_webhook_secret else "pending setup"
    )
    print(f"Telegram controls {telegram_state}", flush=True)
    try:
        server.serve_forever()
    except KeyboardInterrupt:
        print("Webhook listener stopping", flush=True)


if __name__ == "__main__":
    main()
