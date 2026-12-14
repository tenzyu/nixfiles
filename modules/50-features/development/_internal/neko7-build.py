"""Persistent single-consumer jobs, with separate build and execution policies."""
from __future__ import annotations

import argparse
from dataclasses import dataclass
from enum import StrEnum
import fcntl
import hashlib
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
# Private argument supplied by the generated Nix wrappers, not a user
# option or writable persistent configuration. The shared UID remains
# a cooperative scheduling boundary, not protection from hostile code.
WORKERS = {w["queue"]: w for w in json.loads(Path(sys.argv.pop(1)).read_text())}
PROFILES = {w["profile"]: w for w in WORKERS.values() if w["profile"] is not None}
EXEC = len(sys.argv) > 1 and sys.argv[1] == "--exec"
if EXEC:
    del sys.argv[1]
PROFILE = "default"
if EXEC and sys.argv[1:2] == ["--profile"]:
    if len(sys.argv) < 3 or sys.argv[2] not in PROFILES:
        sys.exit("unknown execution profile")
    PROFILE = sys.argv[2]
    del sys.argv[1:3]
WORKER = PROFILES[PROFILE] if EXEC else next(w for w in WORKERS.values() if w["profile"] is None)
STATE = HOME / ".local/state"
QUEUE = WORKER["queue"]
ROOT = STATE / QUEUE
def exclusions(worker):
    return [q for q, other in WORKERS.items() if q != worker["queue"]
            and (worker["exclusiveSingleCpu"] or other["exclusiveSingleCpu"])]

EXCLUDES = exclusions(WORKER)
MAX_BATCH = 64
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


def publish(req, id):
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
    return id


def submit(value, id=None):
    req = (request(Path.cwd(), argv=value) if EXEC else request(Path.cwd(), value)).record()
    print(publish(req, id if id is not None else uuid.uuid4().hex))


def submit_batch(values, batch_id):
    # Validate the entire input before publishing any child. A batch is an
    # ordered client-side group of independent jobs, not an atomic build.
    if not 1 <= len(values) <= MAX_BATCH:
        raise ValueError(f"expected 1..{MAX_BATCH} installables")
    if not re.fullmatch(r"[0-9a-f]{32}", batch_id):
        raise ValueError("invalid batch ID")
    requests = [request(Path.cwd(), value).record() for value in values]
    directory = ROOT / "batches"
    directory.mkdir(exist_ok=True)
    manifest = directory / (batch_id + ".json")
    jobs = [hashlib.sha256(f"neko7-build:{batch_id}:{i}".encode()).hexdigest()[:32]
            for i in range(len(requests))]
    record = {"id": batch_id, "jobs": jobs, "requests": requests}
    with (ROOT / "batch.lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        if manifest.exists():
            if json.loads(manifest.read_text()) != record:
                raise ValueError("batch ID already belongs to another request")
        else:
            atomic(manifest, json.dumps(record) + "\n")
        for req, id in zip(requests, jobs):
            publish(req, id)
    print(json.dumps({"id": batch_id, "jobs": jobs}))


def read_batch(id):
    job_path(id)  # validate identifier before accessing a filename
    record = json.loads((ROOT / "batches" / (id + ".json")).read_text())
    return record["jobs"]


def claim(marker):
    # Cooperating workers share admission, including the cleanup interval
    # after the foreground command exits. This is scheduling, NOT a new
    # security boundary against code running as the shared MCP UID.
    while True:
        with (STATE / "neko7-admission.lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            job = job_path(marker.name)
            if (job / "cancel").exists():
                state(job, Phase.CANCELLED)
                marker.unlink(missing_ok=True)
                return False
            if not any((STATE / q / "active").exists() for q in EXCLUDES):
                atomic(ACTIVE, marker.name)
                state(job, Phase.RUNNING)
                marker.unlink()
                return True
        time.sleep(0.25)


def recover():
    if not ACTIVE.exists():
        return
    id = ACTIVE.read_text().strip()
    job = job_path(id)
    record = json.loads((job / "status.json").read_text())
    phase = Phase(record["state"])
    if phase == Phase.RUNNING:
        state(job, Phase.INTERRUPTED)
    elif phase == Phase.FINISHING:
        # Only invoked after the previous systemd unit has stopped its process tree.
        record.update(state=record.pop("outcome"), updatedAt=time.time())
        atomic(job / "status.json", json.dumps(record) + "\n")
    if phase != Phase.QUEUED:
        (PENDING / id).unlink(missing_ok=True)
    ACTIVE.unlink(missing_ok=True)


def finish(job, outcome: Phase, code=None):
    state(job, Phase.FINISHING, code, outcome)


def run_one():
    # systemd serializes this unit and invokes recovery after its process tree stops.
    recover()
    markers = [p for p in PENDING.iterdir() if re.fullmatch(r"[0-9a-f]{32}", p.name)]
    for marker in sorted(markers, key=lambda p: p.stat().st_mtime_ns):
        job = job_path(marker.name)
        if json.loads((job / "status.json").read_text())["state"] != Phase.QUEUED:
            marker.unlink()
            continue
        if not claim(marker):
            continue
        try:
            req = request(**json.loads((job / "request.json").read_text()))
            argv = req.command(job)
            if WORKER["exclusiveSingleCpu"]:
                # Pin the worker before spawning; every ordinary descendant
                # inherits the affinity. This does not reserve a host core.
                cpu = min(os.sched_getaffinity(0))
                os.sched_setaffinity(0, {cpu})
                atomic(job / "affinity.json", json.dumps({"cpu": cpu}) + "\n")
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
        # One job per invocation. Results become terminal in recover,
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
        batch = sub.add_parser("submit-batch")
        batch.add_argument("--id", required=True)
        batch.add_argument("installables", nargs="+")
        batch_status = sub.add_parser("batch-status")
        batch_status.add_argument("id")
    for command in ("status", "logs", "cancel"):
        operation = sub.add_parser(command)
        operation.add_argument("id", nargs="+" if command == "status" else None)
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
    elif args.command == "submit-batch":
        submit_batch(args.installables, args.id)
    elif args.command == "batch-status":
        jobs = read_batch(args.id)
        print(json.dumps({"id": args.id, "jobs": [
            {"id": id, **(observed_state(job_path(id))
              if (job_path(id) / "status.json").is_file() else {"state": "unpublished", "exitCode": None})}
            for id in jobs]}))
    elif args.command == "capabilities":
        print(json.dumps({
            "cwd": str(Path.cwd()), "home": str(HOME),
            "runtimes": {name: shutil.which(name) for name in
                         ("bash", "node", "bun", "git", "python3", "nix", "iets", "neko7-build", "neko7-exec",
                          "jq", "taskset", "time", "hyperfine", "strace", "file", "ip",
                          "tlc", "tlaplus", "java", "rustc", "cargo", "rustfmt", "cargo-clippy",
                          "ffmpeg", "perf", "gdb")},
            "profile": PROFILE,
            "profiles": {
                profile: {
                    "network": "private namespace, loopback only" if w["privateNetwork"] else "existing UID policy",
                    **({"affinity": "one allowed CPU", "excludes": exclusions(w)}
                       if w["exclusiveSingleCpu"] else {}),
                } for profile, w in PROFILES.items()
            },
            "batch": {"submit": "neko7-build submit-batch --id ID INSTALLABLE...",
                      "status": "neko7-build batch-status ID", "maxJobs": MAX_BATCH},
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
    elif args.command == "status":
        records = []
        for id in args.id:
            job = job_path(id)
            if not (job / "status.json").is_file():
                if len(args.id) == 1:
                    raise ValueError("unknown job ID")
                records.append({"id": id, "state": "unknown", "exitCode": None})
            else:
                record = observed_state(job)
                records.append({"id": id, **record} if len(args.id) > 1 else record)
        print(json.dumps(records[0] if len(records) == 1 else records))
    else:
        job = job_path(args.id)
        if not (job / "status.json").is_file():
            raise ValueError("unknown job ID")
        if args.command == "logs":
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
