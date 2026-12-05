#!/usr/bin/env python3

import hashlib
import hmac
import json
import os
from http.server import BaseHTTPRequestHandler, ThreadingHTTPServer
from pathlib import Path
import subprocess
from datetime import datetime, timezone
import uuid


HOST = "127.0.0.1"
PORT = 8765
EXPECTED_REPOSITORY = "x6455/Gomez-"
BUILD_SCRIPT = Path("/home/ubuntu/Gomez-/scripts/local_ci/build_release_apk.sh")
LOG_DIRECTORY = Path("/home/ubuntu/.local/state/gomez-apk-webhook")
SECRET_FILE = Path("/home/ubuntu/.config/gomez-apk-webhook/secret.env")
MAX_BODY_SIZE = 1024 * 1024


def load_webhook_secret():
    secret = os.environ.get("GITHUB_WEBHOOK_SECRET")
    if secret:
        return secret

    try:
        lines = SECRET_FILE.read_text(encoding="utf-8").splitlines()
    except OSError:
        return ""

    for line in lines:
        key, separator, value = line.partition("=")
        if separator and key.strip() == "GITHUB_WEBHOOK_SECRET":
            value = value.strip()
            if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
                value = value[1:-1]
            return value
    return ""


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

    def do_POST(self):
        if self.path != "/github-webhook":
            self._respond(404, "Not found")
            return

        try:
            body_size = int(self.headers.get("Content-Length", "0"))
        except ValueError:
            self._respond(400, "Invalid content length")
            return

        if body_size <= 0 or body_size > MAX_BODY_SIZE:
            self._respond(413, "Invalid payload size")
            return

        body = self.rfile.read(body_size)
        secret = self.server.webhook_secret
        signature = self.headers.get("X-Hub-Signature-256", "")
        expected_signature = "sha256=" + hmac.new(
            secret.encode("utf-8"), body, hashlib.sha256
        ).hexdigest()

        if not secret or not hmac.compare_digest(signature, expected_signature):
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
            payload = json.loads(body)
        except json.JSONDecodeError:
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

        LOG_DIRECTORY.mkdir(parents=True, exist_ok=True)
        timestamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%SZ")
        log_path = LOG_DIRECTORY / f"build-{timestamp}-{uuid.uuid4().hex[:8]}.log"
        environment = os.environ.copy()
        environment.pop("GITHUB_WEBHOOK_SECRET", None)
        environment["GOMEZ_BUILD_LOG_PATH"] = str(log_path)
        try:
            with log_path.open("ab") as build_log:
                subprocess.Popen(
                    [str(BUILD_SCRIPT)],
                    stdin=subprocess.DEVNULL,
                    stdout=build_log,
                    stderr=subprocess.STDOUT,
                    start_new_session=True,
                    env=environment,
                )
        except OSError:
            self._respond(500, "Could not start build job")
            return

        self._respond(202, "Build accepted")

    def log_message(self, format_string, *args):
        super().log_message(format_string, *args)


def main():
    secret = load_webhook_secret()
    if not secret:
        raise SystemExit(f"Webhook secret is not configured in {SECRET_FILE}")
    if not BUILD_SCRIPT.is_file():
        raise SystemExit(f"Build script not found: {BUILD_SCRIPT}")

    server = ThreadingHTTPServer((HOST, PORT), WebhookHandler)
    server.webhook_secret = secret
    server.daemon_threads = True
    print(f"Listening on http://{HOST}:{PORT}/github-webhook", flush=True)
    server.serve_forever()


if __name__ == "__main__":
    main()
