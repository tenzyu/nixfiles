#!/usr/bin/env python3
"""Read-only host-side sampler. Does not print credentials or raw MCP messages."""
import argparse
import collections
import json
import math
import pathlib
import re
import subprocess
import time

CGROUP = pathlib.Path("/sys/fs/cgroup")
PROC = pathlib.Path("/proc")
LISTENER = "neko7-mcp.service"
PROPERTIES = ("MainPID", "ControlGroup", "TasksMax", "MemoryMax", "MemoryHigh",
              "CPUQuotaPerSecUSec", "NeedDaemonReload", "ExecStart",
              "ActiveState", "SubState")


def read(path):
    try:
        return path.read_text()
    except (OSError, UnicodeError):
        return None


def scalar(path):
    value = read(path)
    if value is None:
        return None
    value = value.strip()
    return int(value) if value.isdecimal() else value


def pairs(path):
    return {k: int(v) for k, v in
            (line.split() for line in (read(path) or "").splitlines())}


def show(unit, properties=PROPERTIES):
    result = subprocess.run(
        ["systemctl", "show", unit, "--no-pager",
         *["--property=" + p for p in properties]],
        capture_output=True, text=True, check=False,
    )
    if result.returncode:
        return {}
    return dict(line.split("=", 1) for line in result.stdout.splitlines() if "=" in line)


def discover_units():
    # Measure the loaded systemd graph, not a second copy of the Nix worker plan.
    listener = show(LISTENER, ("Requires", "Slice"))
    paths = sorted(p for p in listener.get("Requires", "").split()
                   if p.startswith("neko7-mcp-") and p.endswith(".path"))
    slice_unit = listener.get("Slice", "")
    if not paths or not slice_unit.endswith(".slice"):
        raise SystemExit("MCP worker topology unavailable; run on the host")
    workers = []
    for path in paths:
        targets = show(path, ("Triggers",)).get("Triggers", "").split()
        if len(targets) != 1 or not targets[0].endswith(".service"):
            raise SystemExit(f"Invalid worker trigger: {path}")
        workers.append(targets[0])
    if LISTENER in workers or len(set(workers)) != len(workers):
        raise SystemExit("MCP worker topology has ambiguous service ownership")
    return (LISTENER, *workers, slice_unit)


def flag(argv, key):
    try:
        index = argv.index(key)
        return argv[index + 1]
    except (ValueError, IndexError):
        return None


def closure(value):
    match = re.search(r"/nix/store/[^/\s]+(?=/node_modules/)", value)
    return match.group() if match else None


def effective_config(unit):
    props = show(unit)
    if not props:
        return {}
    pid = int(props.get("MainPID") or "0")
    argv = (read(PROC / str(pid) / "cmdline") or "").split("\0") if pid else []
    path = re.search(r"path=(/nix/store/[^\s;]+)", props.pop("ExecStart", ""))
    declared_script = read(pathlib.Path(path.group(1))) if path else None
    declared_timeout = re.search(r"--sessionTimeout\s+([0-9]+)", declared_script or "")
    # Only allowlisted numeric environment settings are retained. Never emit
    # arbitrary command-line arguments, environment, credential paths or logs.
    env = {}
    if pid:
        for field in (read(PROC / str(pid) / "environ") or "").split("\0"):
            key, _, value = field.partition("=")
            if key in ("NEKO7_MCP_MAX_SESSIONS", "NEKO7_MCP_SSE_LEASE_MS"):
                env[key] = int(value) if value.isdecimal() else "invalid"
    actual_timeout = flag(argv, "--sessionTimeout")
    if actual_timeout and not actual_timeout.isdecimal():
        actual_timeout = None
    expected = int(declared_timeout.group(1)) if declared_timeout else None
    actual = int(actual_timeout) if actual_timeout else None
    declared_closure = closure(declared_script or "")
    effective_closure = next((c for arg in argv if (c := closure(arg))), None)
    return {
        **props, "declared_session_timeout_ms": expected,
        "effective_session_timeout_ms": actual,
        "timeout_matches": expected == actual if expected is not None and actual is not None else None,
        "declared_closure": declared_closure, "effective_closure": effective_closure,
        "closure_matches": declared_closure == effective_closure if declared_closure and effective_closure else None,
        "effective_policy": env,
    }


def proc(pid):
    directory = PROC / str(pid)
    raw = read(directory / "stat")
    if raw is None:
        return None
    # comm can contain spaces and parentheses; fields after the final ')' are
    # stable. A PID alone is not a process identity.
    fields = raw[raw.rfind(")") + 2:].split()
    if len(fields) < 20:
        return None
    argv = (read(directory / "cmdline") or "").split("\0")
    try:
        exe = (directory / "exe").resolve(strict=True).name
    except OSError:
        exe = ""
    node = exe == "node" or exe.startswith("nodejs")
    gateway = node and any("supergateway" in arg or arg.endswith("/neko7-mcp-http.mjs") for arg in argv)
    dc = node and not gateway and any("desktop-commander" in arg for arg in argv)
    pss = re.search(r"^Pss:\s+(\d+)\s+kB", read(directory / "smaps_rollup") or "", re.M)
    status = read(directory / "status") or ""
    rss = re.search(r"^VmRSS:\s+(\d+)\s+kB", status, re.M)
    return {
        "pid": pid, "start_ticks": int(fields[19]), "ppid": int(fields[1]),
        "pgid": int(fields[2]), "threads": int(fields[17]), "state": fields[0],
        "pss_bytes": int(pss.group(1)) * 1024 if pss else None,
        "rss_bytes": int(rss.group(1)) * 1024 if rss else None,
        "role": "desktop-commander" if dc else "gateway" if gateway else "other",
    }


def cgroup_sample(group, with_processes=False):
    if not group or not group.startswith("/"):
        return None
    directory = CGROUP / group.lstrip("/")
    if not directory.is_dir():
        return None
    result = {key: scalar(directory / key) for key in (
        "pids.current", "pids.max", "memory.current", "memory.peak",
        "memory.max", "memory.high", "cpu.max")}
    result.update({key: pairs(directory / key) for key in ("pids.events", "memory.events", "cpu.stat")})
    result.update({key: read(directory / key) for key in ("cpu.pressure", "memory.pressure", "io.pressure")})
    if with_processes:
        pids = {int(pid) for f in [directory / "cgroup.procs", *directory.glob("**/cgroup.procs")]
                for pid in (read(f) or "").split() if pid.isdecimal()}
        processes = [p for pid in sorted(pids) if (p := proc(pid)) is not None]
        result["processes"] = processes
        result["dc_instances"] = sum(p["role"] == "desktop-commander" for p in processes)
        result["zombies"] = sum(p["state"] == "Z" for p in processes)
        result["uninterruptible"] = sum(p["state"] == "D" for p in processes)
        # Includes wrapper and same-group descendants; escaped groups require
        # manual lineage review. PSS is not the same as cgroup memory.current.
        groups = {p["pgid"] for p in processes if p["role"] == "desktop-commander"}
        result["instance_costs"] = []
        for pgid in sorted(groups):
            members = [p for p in processes if p["pgid"] == pgid]
            ps = [p["pss_bytes"] for p in members]
            result["instance_costs"].append({
                "pgid": pgid, "tasks": sum(p["threads"] for p in members),
                "pss_bytes": sum(ps) if all(x is not None for x in ps) else None,
            })
    return result


def distribution(values):
    values = sorted(v for v in values if isinstance(v, (int, float)))
    if not values:
        return None
    def quantile(q):
        return values[max(0, math.ceil(q * len(values)) - 1)]
    return {"count": len(values), "min": values[0], "p50": quantile(.5),
            "p95": quantile(.95), "p99": quantile(.99), "max": values[-1]}


def journal_events(since, until):
    result = subprocess.run(["journalctl", "-u", LISTENER, "--since", "@" + str(int(since)),
                             "--until", "@" + str(math.ceil(until)), "-o", "json", "--no-pager"],
                            capture_output=True, text=True, check=False)
    if result.returncode:
        return {"available": False}
    created, closed, seen_closed, lifetimes, counts, accesses = {}, {}, set(), [], collections.Counter(), {}
    response_counts = []
    for line in result.stdout.splitlines():
        try:
            row = json.loads(line)
            msg = row["MESSAGE"]
            stamp = int(row["__REALTIME_TIMESTAMP"]) / 1e6
        except (ValueError, KeyError, TypeError):
            continue
        if not isinstance(msg, str) or not since <= stamp <= until:
            continue
        # The upstream JSON logger may wrap these strings. Parse only known
        # lifecycle events and never persist the original message or session ID.
        match = re.search(r"Session access count 0 -> 1 for ([0-9a-f-]{36}) \(new session\)", msg)
        if match:
            created.setdefault(match.group(1), stamp)
            counts["created"] += 1
        match = re.search(r"StreamableHttp connection closed \(session ([0-9a-f-]{36})\)", msg)
        if match:
            sid = match.group(1)
            if sid not in seen_closed:
                seen_closed.add(sid)
                counts["closed"] += 1
                closed[sid] = stamp
                if sid in created:
                    lifetimes.append(stamp - created[sid])
            accesses.pop(sid, None)
        match = re.search(r"Session access count (\d+) -> (\d+) for ([0-9a-f-]{36})", msg)
        if match:
            accesses[match.group(3)] = int(match.group(2))
            response_counts.append(sum(accesses.values()))
        for label, marker in (
            ("ping_sent", "Sending session liveness ping"),
            ("compatibility_preserved", "preserving session for compatibility"),
            ("lease_expired", "neko7 idle SSE lease expired"),
            ("admission_rejected", "neko7 session admission rejected"),
            ("child_exit", "Child exited:"),
        ):
            if marker in msg:
                counts[label] += 1
    return {"available": True, "counts": dict(counts),
            "observed_lifetime_seconds": distribution(lifetimes),
            "observed_active_responses": distribution(response_counts),
            "left_censored_closures": len(set(closed) - set(created)),
            "right_censored_creations": len(set(created) - set(closed)),
            "coverage": "journal pattern matches only; missing or rotated messages are not zero events"}


def summarize(samples, units):
    result = {}
    for unit in units:
        rows = [s["units"][unit] for s in samples if s["units"][unit] is not None]
        if not rows:
            continue
        result[unit] = {k: distribution([r.get(k) for r in rows])
                        for k in ("pids.current", "memory.current", "dc_instances", "zombies", "uninterruptible")}
        for event in ("pids.events", "memory.events", "cpu.stat"):
            first, last = rows[0].get(event, {}), rows[-1].get(event, {})
            result[unit][event + ".delta"] = {
                k: last[k] - first[k] for k in first.keys() & last.keys()}
        costs = [c for r in rows for c in r.get("instance_costs", [])]
        result[unit]["group_tasks"] = distribution([c["tasks"] for c in costs])
        result[unit]["group_pss_bytes"] = distribution([c["pss_bytes"] for c in costs])
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--seconds", type=int, default=300)
    parser.add_argument("--interval", type=float, default=1)
    args = parser.parse_args()
    if args.seconds < 1 or not math.isfinite(args.interval) or args.interval < .2:
        parser.error("seconds must be positive; interval must be at least 0.2s")
    units = discover_units()
    before = {unit: effective_config(unit) for unit in units}
    groups = {unit: config.get("ControlGroup") for unit, config in before.items()}
    if not groups[LISTENER]:
        raise SystemExit("MCP listener cgroup unavailable; run on the host")
    since = time.time()
    deadline = time.monotonic() + args.seconds
    samples = []
    while True:
        samples.append({"unix_seconds": time.time(), "units": {
            unit: cgroup_sample(group, unit == LISTENER) for unit, group in groups.items()}})
        remaining = deadline - time.monotonic()
        if remaining <= 0:
            break
        time.sleep(min(args.interval, remaining))
    until = time.time()
    print(json.dumps({"schema": 1, "started": since, "ended": until,
                      "before": before, "after": {u: effective_config(u) for u in units},
                      "summary": summarize(samples, units), "journal": journal_events(since, until),
                      "samples": samples}, indent=2))


if __name__ == "__main__":
    main()
