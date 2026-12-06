#!/usr/bin/env python3

from contextlib import contextmanager
from datetime import datetime, timezone
import fcntl
import json
import os
from pathlib import Path
import sys
import tempfile
import uuid


STATE_DIRECTORY = Path("/home/ubuntu/.local/state/gomez-apk-webhook")
JOBS_FILE = STATE_DIRECTORY / "jobs.json"
LOCK_FILE = STATE_DIRECTORY / "jobs.lock"
TERMINAL_STATES = {"succeeded", "failed", "canceled", "skipped"}


def timestamp():
    return datetime.now(timezone.utc).isoformat(timespec="microseconds")


def _read_state():
    try:
        state = json.loads(JOBS_FILE.read_text(encoding="utf-8"))
    except FileNotFoundError:
        return {"jobs": [], "paused": False}
    if not isinstance(state, dict) or not isinstance(state.get("jobs"), list):
        raise RuntimeError(f"Invalid build queue state file: {JOBS_FILE}")
    state.setdefault("paused", False)
    return state


def _write_state(state):
    STATE_DIRECTORY.mkdir(mode=0o700, parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(
        mode="w", encoding="utf-8", dir=STATE_DIRECTORY, delete=False
    ) as state_file:
        json.dump(state, state_file, separators=(",", ":"))
        state_file.write("\n")
        temporary_path = Path(state_file.name)
    os.chmod(temporary_path, 0o600)
    os.replace(temporary_path, JOBS_FILE)


@contextmanager
def _locked_state():
    STATE_DIRECTORY.mkdir(mode=0o700, parents=True, exist_ok=True)
    with LOCK_FILE.open("a+") as lock_file:
        fcntl.flock(lock_file, fcntl.LOCK_EX)
        yield _read_state()


def _save(state):
    _write_state(state)


def read_jobs():
    with _locked_state() as state:
        return [dict(job) for job in state["jobs"]]


def queue_paused():
    with _locked_state() as state:
        return bool(state.get("paused", False))


def set_queue_paused(paused):
    with _locked_state() as state:
        state["paused"] = bool(paused)
        _save(state)
        return state["paused"]


def get_job(job_id):
    with _locked_state() as state:
        for job in state["jobs"]:
            if job.get("id") == job_id:
                return dict(job)
    return None


def enqueue_job(
    commit,
    log_path=None,
    source="push",
    retry_of=None,
    callback_key=None,
):
    with _locked_state() as state:
        jobs = state["jobs"]
        if callback_key:
            for job in jobs:
                if job.get("callback_key") == callback_key:
                    return dict(job), False
        if source == "push":
            for job in reversed(jobs):
                if job.get("commit") == commit and job.get("status") in {
                    "waiting",
                    "running",
                    "succeeded",
                }:
                    return dict(job), False

        job_id = uuid.uuid4().hex[:8]
        job = {
            "id": job_id,
            "commit": commit,
            "source": source,
            "retry_of": retry_of,
            "callback_key": callback_key,
            "status": "waiting",
            "stage": "Waiting for build slot",
            "queued_at": timestamp(),
            "started_at": None,
            "finished_at": None,
            "cancel_requested": False,
            "pid": None,
            "process_group": None,
            "artifact": None,
            "log_path": str(log_path or STATE_DIRECTORY / f"build-{job_id}.log"),
        }
        jobs.append(job)
        _save(state)
        return dict(job), True


def update_job(job_id, **changes):
    with _locked_state() as state:
        for job in state["jobs"]:
            if job.get("id") == job_id:
                if job.get("status") in TERMINAL_STATES:
                    return dict(job)
                job.update(changes)
                job["updated_at"] = timestamp()
                _save(state)
                return dict(job)
    raise KeyError(f"Unknown build job: {job_id}")


def request_cancel(job_id):
    with _locked_state() as state:
        for job in state["jobs"]:
            if job.get("id") != job_id:
                continue
            if job.get("status") == "waiting":
                job.update(
                    status="canceled",
                    stage="Canceled before start",
                    finished_at=timestamp(),
                    updated_at=timestamp(),
                )
                _save(state)
                return dict(job), "canceled_waiting"
            if job.get("status") == "running":
                if job.get("cancel_requested"):
                    return dict(job), "already_canceling"
                job.update(
                    cancel_requested=True,
                    stage="Cancel requested",
                    updated_at=timestamp(),
                )
                _save(state)
                return dict(job), "cancel_requested"
            return dict(job), job.get("status", "finished")
    return None, "not_found"


def claim_next_job():
    with _locked_state() as state:
        if state.get("paused", False):
            return None
        waiting = [
            job for job in state["jobs"] if job.get("status") == "waiting"
        ]
        if not waiting:
            return None
        job = min(waiting, key=lambda item: (item.get("queued_at", ""), item["id"]))
        job.update(
            status="running",
            stage="Starting",
            started_at=timestamp(),
            cancel_requested=False,
            updated_at=timestamp(),
        )
        _save(state)
        return dict(job)


def set_stage(job_id, stage):
    with _locked_state() as state:
        for job in state["jobs"]:
            if job.get("id") == job_id:
                if job.get("status") == "running" and not job.get(
                    "cancel_requested"
                ):
                    job.update(stage=stage, updated_at=timestamp())
                    _save(state)
                return dict(job)
    raise KeyError(f"Unknown build job: {job_id}")


def finish_job(job_id, status, stage=None, artifact=None):
    if status not in TERMINAL_STATES:
        raise ValueError(f"Invalid terminal build status: {status}")
    with _locked_state() as state:
        for job in state["jobs"]:
            if job.get("id") == job_id:
                if job.get("status") in TERMINAL_STATES:
                    return dict(job)
                job.update(
                    status=status,
                    stage=stage or status.capitalize(),
                    artifact=artifact,
                    finished_at=timestamp(),
                    cancel_requested=False,
                    updated_at=timestamp(),
                )
                _save(state)
                return dict(job)
    raise KeyError(f"Unknown build job: {job_id}")


def main(arguments):
    if len(arguments) < 3:
        raise SystemExit(
            "Usage: job_state.py stage JOB_ID STAGE | "
            "finish JOB_ID STATUS STAGE [ARTIFACT]"
        )
    command, job_id, value, *extra = arguments
    if command == "stage":
        set_stage(job_id, value)
    elif command == "finish":
        finish_job(
            job_id,
            value,
            stage=extra[0] if extra else None,
            artifact=extra[1] if len(extra) > 1 else None,
        )
    else:
        raise SystemExit(f"Unknown job state command: {command}")


if __name__ == "__main__":
    main(sys.argv[1:])
