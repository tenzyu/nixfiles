"""Persistent, single-consumer build requests for neko7's private Nix store."""
import argparse
import fcntl
import json
import os
from pathlib import Path
import re
import signal
import subprocess
import sys
import time
import uuid

HOME = Path.home().resolve()
ROOT = HOME / ".local/state/neko7-build"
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


def state(job, phase, code=None):
    atomic(job / "status.json", json.dumps({
        "state": phase, "exitCode": code, "updatedAt": time.time(),
    }) + "\n")


def request(cwd, installable):
    cwd = Path(cwd).resolve(strict=True)
    if not cwd.is_dir() or not cwd.is_relative_to(HOME):
        raise ValueError("build directory must be within the MCP home")
    if not installable or installable.startswith("-") or len(installable) > 4096:
        raise ValueError("expected one Nix installable, not an option")
    return {"cwd": str(cwd), "installable": installable}


def submit(installable):
    req = request(Path.cwd(), installable)
    id = uuid.uuid4().hex
    job = job_path(id)
    job.mkdir()
    atomic(job / "request.json", json.dumps(req) + "\n")
    state(job, "queued")
    atomic(PENDING / id, "")
    print(id)


def recover():
    if not ACTIVE.exists():
        return
    id = ACTIVE.read_text().strip()
    job = job_path(id)
    phase = json.loads((job / "status.json").read_text())["state"]
    if phase == "running":
        state(job, "interrupted")
    if phase != "queued":
        (PENDING / id).unlink(missing_ok=True)
    ACTIVE.unlink(missing_ok=True)


def run_one():
    # systemd serializes this unit and invokes recovery after its process tree stops.
    recover()
    markers = [p for p in PENDING.iterdir() if re.fullmatch(r"[0-9a-f]{32}", p.name)]
    for marker in sorted(markers, key=lambda p: p.stat().st_mtime_ns):
        job = job_path(marker.name)
        if json.loads((job / "status.json").read_text())["state"] != "queued":
            marker.unlink()
            continue
        if (job / "cancel").exists():
            state(job, "cancelled")
            marker.unlink()
            continue
        atomic(ACTIVE, marker.name)
        state(job, "running")
        marker.unlink()
        try:
            req = request(**json.loads((job / "request.json").read_text()))
            with (job / "build.log").open("ab", buffering=0) as log:
                proc = subprocess.Popen([
                    "nix", "build", "-L", "--print-out-paths",
                    "--out-link", str(job / "result"),
                    "--option", "sandbox", "true",
                    "--option", "sandbox-fallback", "false",
                    "--option", "accept-flake-config", "false",
                    req["installable"],
                ], cwd=req["cwd"], stdin=subprocess.DEVNULL,
                    stdout=log, stderr=subprocess.STDOUT, start_new_session=True)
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
            state(job, "cancelled" if cancelled else "succeeded" if rc == 0 else "failed", rc)
        except (OSError, ValueError, TypeError) as exc:
            with (job / "build.log").open("a") as log:
                print(exc, file=log)
            state(job, "failed", 1)
        ACTIVE.unlink(missing_ok=True)
        # One build per unit invocation; systemd cleans all descendants before reactivation.
        return


def main():
    os.umask(0o077)
    for directory in (JOBS, PENDING):
        directory.mkdir(parents=True, exist_ok=True)
    parser = argparse.ArgumentParser(prog="neko7-build")
    sub = parser.add_subparsers(dest="command", required=True)
    sub.add_parser("submit").add_argument("installable")
    for command in ("status", "logs", "cancel"):
        sub.add_parser(command).add_argument("id")
    for command in ("worker", "recover", "list"):
        sub.add_parser(command)
    args = parser.parse_args()
    if args.command == "submit":
        submit(args.installable)
    elif args.command in ("worker", "recover"):
        with (ROOT / "worker.lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            (run_one if args.command == "worker" else recover)()
    elif args.command == "list":
        for job in sorted(JOBS.iterdir()):
            if (job / "status.json").is_file():
                print(job.name, json.loads((job / "status.json").read_text())["state"])
    else:
        job = job_path(args.id)
        if not (job / "status.json").is_file():
            raise ValueError("unknown job ID")
        if args.command == "status":
            print((job / "status.json").read_text(), end="")
        elif args.command == "logs":
            with (job / "build.log").open("rb") as log:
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
