"""Persistent single-consumer jobs, with separate build and execution policies."""
from __future__ import annotations

import argparse
from dataclasses import dataclass
from enum import StrEnum
import fcntl
import json
import os
from pathlib import Path
import re
import signal
import shutil
import subprocess
import sys
import time
import uuid

HOME = Path.home().resolve()
EXEC = len(sys.argv) > 1 and sys.argv[1] == "--exec"
if EXEC:
    del sys.argv[1]
ROOT = HOME / (".local/state/neko7-exec" if EXEC else ".local/state/neko7-build")
JOBS = ROOT / "jobs"
PENDING = ROOT / "pending"
ACTIVE = ROOT / "active"


def atomic(path, text):
    tmp = path.with_name("." + path.name + "." + uuid.uuid4().hex)
    with tmp.open("x") as file:
        file.write(text)
        file.flush()
        os.fsync(file.fileno())
    os.replace(tmp, path)
    fd = os.open(path.parent, os.O_DIRECTORY)
    try:
        os.fsync(fd)
    finally:
        os.close(fd)


def job_path(id):
    if not re.fullmatch(r"[0-9a-f]{32}", id):
        raise ValueError("invalid job ID")
    return JOBS / id


def state(job, phase: Phase, code=None, outcome: Phase | None = None):
    record = {"state": phase, "exitCode": code, "updatedAt": time.time()}
    if outcome is not None:
        record["outcome"] = outcome
    if EXEC and code is not None and code < 0:
        record.update(exitCode=None, signal=-code)
    atomic(job / "status.json", json.dumps(record) + "\n")


@dataclass(frozen=True)
class BuildRequest:
    cwd: str
    installable: str

    def record(self):
        return {"cwd": self.cwd, "installable": self.installable}

    def command(self, job):
        return [
            "nix", "build", "-L", "--print-out-paths",
            "--out-link", str(job / "result"),
            "--option", "sandbox", "true",
            "--option", "sandbox-fallback", "false",
            "--option", "accept-flake-config", "false",
            self.installable,
        ]


@dataclass(frozen=True)
class ExecRequest:
    cwd: str
    argv: tuple[str, ...]

    def record(self):
        return {"cwd": self.cwd, "argv": list(self.argv)}

    def command(self, job):
        return self.argv


class Phase(StrEnum):
    QUEUED = "queued"
    RUNNING = "running"
    FINISHING = "finishing"
    SUCCEEDED = "succeeded"
    FAILED = "failed"
    CANCELLED = "cancelled"
    INTERRUPTED = "interrupted"
    UNPUBLISHED = "unpublished"


def request(cwd, installable=None, argv=None):
    cwd = Path(cwd).resolve(strict=True)
    if not cwd.is_dir() or not cwd.is_relative_to(HOME):
        raise ValueError("job directory must be within the MCP home")
    if EXEC:
        if installable is not None or not isinstance(argv, list) or not argv or not all(isinstance(a, str) and "\0" not in a for a in argv) or not argv[0] or len(json.dumps(argv)) > 65536:
            raise ValueError("expected nonempty command argv (max 64 KiB)")
        return ExecRequest(str(cwd), tuple(argv))
    if argv is not None or not isinstance(installable, str) or not installable or installable.startswith("-") or len(installable) > 4096:
        raise ValueError("expected one Nix installable, not an option")
    return BuildRequest(str(cwd), installable)


def submit(value, id=None):
    req = (request(Path.cwd(), argv=value) if EXEC else request(Path.cwd(), value)).record()
    id = id if id is not None else uuid.uuid4().hex
    job = job_path(id)
    # Serialize publication and idempotent retry, not execution.
    with (ROOT / "submit.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        job.mkdir(exist_ok=True)
        req_file = job / "request.json"
        status_file = job / "status.json"
        if req_file.exists():
            if json.loads(req_file.read_text()) != req:
                raise ValueError("job ID already belongs to another request")
        else:
            if status_file.exists():
                raise ValueError("job request missing; refusing to overwrite")
            atomic(req_file, json.dumps(req) + "\n")
        if not status_file.exists():
            state(job, Phase.QUEUED)
        if json.loads(status_file.read_text())["state"] == Phase.QUEUED:
            # A retry after an interrupted submit completes publication.
            # A concurrent claim publishes running before removing its marker.
            if not (PENDING / id).exists():
                atomic(PENDING / id, "")
    print(id)


def recover():
    if not ACTIVE.exists():
        return
    id = ACTIVE.read_text().strip()
    job = job_path(id)
    record = json.loads((job / "status.json").read_text())
    phase = Phase(record["state"])
    if phase == Phase.RUNNING:
        state(job, Phase.INTERRUPTED)
    elif EXEC and phase == Phase.FINISHING:
        # Only invoked after the previous systemd unit has stopped its process tree.
        record.update(state=record.pop("outcome"), updatedAt=time.time())
        atomic(job / "status.json", json.dumps(record) + "\n")
    if phase != Phase.QUEUED:
        (PENDING / id).unlink(missing_ok=True)
    ACTIVE.unlink(missing_ok=True)


def finish(job, outcome: Phase, code=None):
    if EXEC:
        state(job, Phase.FINISHING, code, outcome)
    else:
        state(job, outcome, code)


def run_one():
    # systemd serializes this unit and invokes recovery after its process tree stops.
    recover()
    markers = [p for p in PENDING.iterdir() if re.fullmatch(r"[0-9a-f]{32}", p.name)]
    for marker in sorted(markers, key=lambda p: p.stat().st_mtime_ns):
        job = job_path(marker.name)
        if json.loads((job / "status.json").read_text())["state"] != Phase.QUEUED:
            marker.unlink()
            continue
        if (job / "cancel").exists():
            state(job, Phase.CANCELLED)
            marker.unlink()
            continue
        atomic(ACTIVE, marker.name)
        state(job, Phase.RUNNING)
        marker.unlink()
        try:
            req = request(**json.loads((job / "request.json").read_text()))
            argv = req.command(job)
            with (job / ("stdout.log" if EXEC else "build.log")).open("ab", buffering=0) as log, \
                    (job / "stderr.log" if EXEC else Path(os.devnull)).open("ab", buffering=0) as err:
                proc = subprocess.Popen(argv, cwd=req.cwd, stdin=subprocess.DEVNULL,
                    stdout=log, stderr=err if EXEC else subprocess.STDOUT, start_new_session=True)
                cancelled = False
                while proc.poll() is None:
                    if (job / "cancel").exists():
                        cancelled = True
                        try:
                            os.killpg(proc.pid, signal.SIGTERM)
                        except ProcessLookupError:
                            pass
                        try:
                            proc.wait(timeout=10)
                        except subprocess.TimeoutExpired:
                            try:
                                os.killpg(proc.pid, signal.SIGKILL)
                            except ProcessLookupError:
                                pass
                            proc.wait()
                        break
                    time.sleep(0.25)
                rc = proc.wait()
            outcome = Phase.CANCELLED if cancelled else Phase.SUCCEEDED if rc == 0 else Phase.FAILED
            finish(job, outcome, rc)
        except (OSError, ValueError, TypeError) as exc:
            with (job / ("stderr.log" if EXEC else "build.log")).open("a") as log:
                print(exc, file=log)
            finish(job, Phase.FAILED, None if EXEC else 1)
        if not EXEC:
            ACTIVE.unlink(missing_ok=True)
        # One job per invocation. Generic results become terminal in recover,
        # after systemd has stopped remaining processes and closed their logs.
        return


def observed_state(job):
    record = json.loads((job / "status.json").read_text())
    if record["state"] == Phase.QUEUED and not (PENDING / job.name).exists():
        # The status file can be published before the queue marker. Re-read
        # because a concurrent claim may have advanced the state.
        try:
            claimed = ACTIVE.read_text().strip() == job.name
        except FileNotFoundError:
            claimed = False
        record = json.loads((job / "status.json").read_text())
        if record["state"] == Phase.QUEUED and not claimed and not (PENDING / job.name).exists():
            record["state"] = Phase.UNPUBLISHED
    return record


def main():
    os.umask(0o077)
    for directory in (JOBS, PENDING):
        directory.mkdir(parents=True, exist_ok=True)
    parser = argparse.ArgumentParser(prog="neko7-exec" if EXEC else "neko7-build")
    sub = parser.add_subparsers(dest="command", required=True)
    submission = sub.add_parser("submit")
    submission.add_argument("--id")
    if EXEC:
        submission.add_argument("argv", nargs=argparse.REMAINDER)
        sub.add_parser("capabilities")
    else:
        submission.add_argument("installable")
    for command in ("status", "logs", "cancel"):
        operation = sub.add_parser(command)
        operation.add_argument("id")
        if EXEC and command == "logs":
            operation.add_argument("--stream", choices=("stdout", "stderr"), default="stdout")
    for command in ("worker", "recover", "list"):
        sub.add_parser(command)
    args = parser.parse_args()
    if args.command == "submit":
        if EXEC:
            argv = args.argv[1:] if args.argv[:1] == ["--"] else args.argv
            submit(argv, args.id)
        else:
            submit(args.installable, args.id)
    elif args.command == "capabilities":
        print(json.dumps({
            "cwd": str(Path.cwd()), "home": str(HOME),
            "runtimes": {name: shutil.which(name) for name in
                         ("bash", "node", "bun", "git", "python3", "nix", "neko7-build", "neko7-exec")},
            "execution": "durable-noninteractive", "nixBuild": "neko7-build",
            "retention": "persistent; no automatic eviction",
        }))
    elif args.command in ("worker", "recover"):
        with (ROOT / "worker.lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            (run_one if args.command == "worker" else recover)()
    elif args.command == "list":
        for job in sorted(JOBS.iterdir()):
            if (job / "status.json").is_file():
                print(job.name, observed_state(job)["state"])
    else:
        job = job_path(args.id)
        if not (job / "status.json").is_file():
            raise ValueError("unknown job ID")
        if args.command == "status":
            print(json.dumps(observed_state(job)))
        elif args.command == "logs":
            with (job / (args.stream + ".log" if EXEC else "build.log")).open("rb") as log:
                while chunk := log.read(65536):
                    sys.stdout.buffer.write(chunk)
        elif args.command == "cancel":
            atomic(job / "cancel", "")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError) as exc:
        print(exc, file=sys.stderr)
        sys.exit(1)
