"""Optional wall-clock profile of the existing operator lifecycle."""
from datetime import datetime, timezone
import json
import os
from pathlib import Path
import signal
import socket
import subprocess
import sys
import tempfile


def millis(value):
    seconds, fraction = value.split(".")
    return int(seconds) * 1000 + int((fraction + "000")[:3])


def clock():
    return millis(Path("/proc/uptime").read_text().split()[0])


def cpu_delta(first, last):
    if first is None or last is None:
        return None
    ticks = [b - a for a, b in zip(first, last)]
    total = sum(ticks)
    if min(ticks) < 0 or not total:
        return None
    return {
        "busy_percent": round(100 * sum(ticks[i] for i in (0, 1, 2, 5, 6)) / total, 2),
        "iowait_percent": round(100 * ticks[4] / total, 2),
    }


def pressure_delta(first, last):
    if first is None or last is None:
        return None
    return {
        name: b - a if a is not None and b is not None and b >= a else None
        for name, a, b in zip(("cpu", "io", "memory"), first, last)
    }


def report(lines, began, ended, status, evaluator):
    phases = {}
    steps = []
    active = None
    step = None
    paused = None
    complete = True
    plan_seen = False

    def finish(span, at, counters, pressure, state):
        span["elapsed_ms"] = at - span["start_ms"] - began
        span["status"] = state
        first = span.pop("_cpu")
        span["local_host_cpu"] = cpu_delta(first, counters)
        span["local_host_pressure_some_us"] = pressure_delta(span.pop("_pressure"), pressure)

    def start(at, counters, pressure):
        return {"start_ms": at - began, "elapsed_ms": 0, "status": "running", "_cpu": counters, "_pressure": pressure}

    previous = began
    for line in lines:
        try:
            stamp, verb, key, raw_cpu, raw_pressure = line.split("\t")
            at = millis(stamp)
            counters = tuple(map(int, raw_cpu.split()))
            pressure = tuple(None if value == "-" else int(value) for value in raw_pressure.split())
            if len(pressure) != 3 or any(v is not None and v < 0 for v in pressure):
                raise ValueError("invalid pressure sample")
            if len(counters) != 8 or min(counters) < 0 or not previous <= at <= ended:
                raise ValueError("invalid profile sample")
            previous = at
            if verb == "init":
                keys = key.split(",")
                if plan_seen or keys not in (["local", "activation"], ["evaluation", "remote", "import", "root", "activation"]):
                    raise ValueError("unexpected phase plan")
                plan_seen = True
                phases = {name: {"status": "pending", "elapsed_ms": 0} for name in keys}
            elif verb in ("start", "skip"):
                pending = next((name for name, span in phases.items() if span["status"] == "pending"), None)
                if active is not None or key != pending:
                    raise ValueError("unexpected phase transition")
                if verb == "skip":
                    if key not in ("remote", "import"):
                        raise ValueError("required phase skipped")
                    phases[key]["status"] = "skipped"
                else:
                    active = key
                    phases[key] = start(at, counters, pressure) | {"authentication_wait_ms": 0}
            elif verb == "pause":
                if active != key or paused is not None:
                    raise ValueError("unexpected authentication pause")
                paused = at
            elif verb == "resume":
                if active != key or paused is None:
                    raise ValueError("unexpected authentication resume")
                phases[key]["authentication_wait_ms"] += at - paused
                paused = None
            elif verb == "done":
                if active != key or paused is not None:
                    raise ValueError("unexpected phase completion")
                finish(phases[key], at, counters, pressure, "done")
                active = None
            elif verb == "step_start":
                if step is not None:
                    raise ValueError("overlapping step")
                step = {"name": key, "phase": active} | start(at, counters, pressure)
            elif verb in ("step_end", "step_fail"):
                if step is None or step["name"] != key:
                    raise ValueError("unexpected step completion")
                finish(step, at, counters, pressure, "done" if verb == "step_end" else "failed")
                steps.append(step)
                step = None
            else:
                raise ValueError("unknown profile event")
        except (ValueError, KeyError):
            complete = False
            break

    if step is not None:
        complete = False
        finish(step, ended, None, None, "incomplete")
        steps.append(step)
    if active is not None:
        if paused is not None:
            phases[active]["authentication_wait_ms"] += ended - paused
        finish(phases[active], ended, None, None, "incomplete")
    if not plan_seen or active is not None or any(p["status"] == "pending" for p in phases.values()):
        complete = False

    elapsed = ended - began
    unattributed = elapsed - sum(p["elapsed_ms"] for p in phases.values())
    largest = None
    if complete and elapsed:
        name, ms = max(
            [("unattributed", unattributed)] + [(name, p["elapsed_ms"]) for name, p in phases.items() if p["status"] == "done"],
            key=lambda entry: entry[1],
        )
        largest = {"name": name, "elapsed_ms": ms, "share_percent": round(100 * ms / elapsed, 2)}
    return {
        "schema_version": 1,
        "clock": "linux-proc-uptime",
        "resolution_ms": 10,
        "evaluator": evaluator,
        "exit_status": status,
        "complete": complete,
        "elapsed_ms": elapsed,
        "unattributed_ms": unattributed,
        "largest_bucket": largest,
        "phases": [{"name": name} | span for name, span in phases.items()],
        "steps": steps,
    }


def display(result, path):
    elapsed = result["elapsed_ms"]
    print(f"\nSwitch profile: {elapsed / 1000:.2f}s (exit {result['exit_status']})", file=sys.stderr)
    for phase in result["phases"]:
        name, state = phase["name"], phase["status"]
        if state in ("pending", "skipped"):
            print(f"  {name:16} {state}", file=sys.stderr)
            continue
        ms = phase["elapsed_ms"]
        share = 100 * ms / elapsed if elapsed else 0
        print(f"  {name:16} {ms / 1000:7.2f}s {share:5.1f}%  {state}", file=sys.stderr)
        if phase["authentication_wait_ms"]:
            print(f"    sudo prompt   {phase['authentication_wait_ms'] / 1000:.2f}s (included)", file=sys.stderr)
        cpu = phase.get("local_host_cpu")
        if cpu is not None:
            print(f"    local host CPU {cpu['busy_percent']:.1f}% / iowait {cpu['iowait_percent']:.1f}%", file=sys.stderr)
        pressure = phase.get("local_host_pressure_some_us")
        if pressure and any(value is not None for value in pressure.values()):
            stalls = " / ".join(f"{name} {value / 1000:.1f}ms" for name, value in pressure.items() if value is not None)
            print(f"    local host PSI some: {stalls}", file=sys.stderr)
        for step in result["steps"]:
            if step["phase"] == name:
                print(f"    {step['name']}: {step['elapsed_ms'] / 1000:.2f}s ({step['status']})", file=sys.stderr)
    other = result["unattributed_ms"]
    print(f"  {'unattributed':16} {other / 1000:7.2f}s  (startup, gaps, shutdown)", file=sys.stderr)
    largest = result["largest_bucket"]
    if largest is not None:
        print(f"  Largest time bucket: {largest['name']} ({largest['share_percent']:.1f}%)", file=sys.stderr)
    else:
        print("  Partial profile; no bottleneck ranking.", file=sys.stderr)
    print(f"  JSON: {path}", file=sys.stderr)


def run(script, action, evaluator):
    began = clock()
    started_at = datetime.now(timezone.utc).isoformat()
    root = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "nixfiles/operator"
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    directory = Path(tempfile.mkdtemp(prefix="profile-", dir=root))
    events = directory / "events"
    events.touch(mode=0o600)
    env = dict(os.environ, NIXFILES_PROFILE_EVENTS=str(events.resolve()))
    proc = subprocess.Popen(["bash", script, action, evaluator], env=env)
    interrupted = None

    def forward(signum, _frame):
        nonlocal interrupted
        if interrupted is None:
            interrupted = signum
            if proc.poll() is None:
                try:
                    proc.send_signal(signum)
                except ProcessLookupError:
                    pass

    handlers = {sig: signal.signal(sig, forward) for sig in (signal.SIGINT, signal.SIGTERM)}
    try:
        status = proc.wait()
        status = status if status >= 0 else 128 - status
        if interrupted is not None and status == 0:
            status = 128 + interrupted
        ended = clock()
        try:
            result = report(events.read_text().splitlines(), began, ended, status, evaluator)
            remote = directory / "remote-observation.json"
            result["host"] = socket.gethostname()
            result["started_at"] = started_at
            result["remote_observation"] = None
            if remote.exists():
                try:
                    result["remote_observation"] = json.loads(remote.read_text())
                    remote.unlink()
                except (OSError, ValueError):
                    print("Remote profile observation unavailable", file=sys.stderr)
            projection = directory / "projection-observation.json"
            result["projection_observations"] = None
            if projection.exists():
                try:
                    result["projection_observations"] = json.loads(projection.read_text())
                    projection.unlink()
                except (OSError, ValueError):
                    print("ROM profile observation unavailable", file=sys.stderr)
            path = directory / "profile.json"
            path.write_text(json.dumps(result, indent=2) + "\n")
            events.unlink()
            display(result, path)
        except (OSError, ValueError) as error:
            print(f"Profile unavailable: {error}; events: {events}", file=sys.stderr)
        return status
    finally:
        for sig, handler in handlers.items():
            signal.signal(sig, handler)


if __name__ == "__main__":
    sys.exit(run(*sys.argv[1:]))
