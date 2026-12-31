#!/usr/bin/env python3
"""Read-only Linux desktop memory accounting; exact KiB counters remain authoritative."""
import argparse
import json
import shutil
import subprocess
import os
import re
import time
from datetime import datetime, timezone
from pathlib import Path
from capability_paths import collect_paths, activation_transitions, selected_user, session_prefix


def meminfo():
    result = {}
    for line in Path("/proc/meminfo").read_text().splitlines():
        key, value = line.split(":", 1)
        fields = value.split()
        if len(fields) == 2 and fields[1] == "kB":
            result[key] = int(fields[0])
    return result


def optional_text(path):
    try:
        return Path(path).read_text().strip()
    except OSError:
        return None


def read_at(fd, name):
    with os.fdopen(os.open(name, os.O_RDONLY, dir_fd=fd), errors="replace") as stream:
        return stream.read()


def read_process(pid_directory, detailed=False):
    fd = os.open(pid_directory, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        with os.fdopen(os.open("smaps_rollup", os.O_RDONLY, dir_fd=fd)) as stream:
            fields = dict(re.findall(
                r"^(Pss(?:_Anon|_File|_Shmem)?|Rss|Private_Clean|Private_Dirty|Private_Hugetlb|SwapPss):\s+(\d+)", stream.read(), re.M
            ))
        if "Pss" not in fields:
            return None
        with os.fdopen(os.open("comm", os.O_RDONLY, dir_fd=fd), errors="replace") as stream:
            comm = stream.read().strip()
        row = {
            "pid": int(pid_directory.name),
            "comm": comm,
            **{f"{('swap_pss' if key == 'SwapPss' else key.lower())}_kib": int(value) for key, value in fields.items()
               if detailed or key.startswith("Pss")},
        }
        if detailed:
            if "Private_Clean" in fields and "Private_Dirty" in fields:
                row["uss_kib"] = sum(int(fields.get(k, 0)) for k in
                                     ("Private_Clean", "Private_Dirty", "Private_Hugetlb"))
            row["cgroup"] = next((line[3:] for line in read_at(fd, "cgroup").splitlines()
                                  if line.startswith("0::")), None)
            status = read_at(fd, "status")
            threads = re.search(r"^Threads:\s+(\d+)", status, re.M)
            if threads:
                row["threads"] = int(threads[1])
        return row
    finally:
        os.close(fd)


def process_pss(proc=Path("/proc"), detailed=False):
    rows = []
    unavailable = 0
    for pid_directory in proc.iterdir():
        if not pid_directory.name.isdigit():
            continue
        try:
            row = read_process(pid_directory, detailed)
        except OSError:
            row = None
        if row is None:
            unavailable += 1
        else:
            rows.append(row)
    return rows, unavailable


def generation_path(path):
    try:
        return str(Path(path).resolve(strict=True))
    except OSError:
        return None


def snapshot(detailed=False):
    # KPI first; process enumeration is not an atomic snapshot.
    started = time.monotonic_ns()
    m = meminfo()
    vmstat = {k: int(v) for k, v in
              (line.split() for line in Path("/proc/vmstat").read_text().splitlines())}
    pressure = {k: Path("/proc/pressure", k).read_text().strip()
                for k in ("cpu", "memory", "io")}
    identity = {
        "boot_id": Path("/proc/sys/kernel/random/boot_id").read_text().strip(),
        "current_system": generation_path("/run/current-system"),
        "booted_system": generation_path("/run/booted-system"),
        "online_cpus": optional_text("/sys/devices/system/cpu/online"),
        "kernel": os.uname().release,
        "machine": os.uname().machine,
        "product": optional_text("/sys/class/dmi/id/product_name"),
        "vendor": optional_text("/sys/class/dmi/id/sys_vendor"),
        "cmdline": Path("/proc/cmdline").read_text().strip(),
    }
    timestamp = datetime.now(timezone.utc).isoformat()
    uptime = float(Path("/proc/uptime").read_text().split()[0])
    tunables = {name: optional_text("/proc/sys/vm/" + name) for name in (
        "min_free_kbytes", "watermark_scale_factor", "watermark_boost_factor",
        "lowmem_reserve_ratio", "swappiness", "vfs_cache_pressure", "page-cluster")}
    page_kib = os.sysconf("SC_PAGE_SIZE") // 1024
    low = reserve = 0
    zones = re.split(r"(?=^Node \d+, zone)", Path("/proc/zoneinfo").read_text(), flags=re.M)
    for zone in zones:
        if not zone.startswith("Node"):
            continue
        def field(key):
            match = re.search(rf"^\s+{key}\s+(\d+)", zone, re.M)
            return int(match[1]) if match else 0
        match = re.search(r"protection:\s*\(([^)]*)\)", zone)
        protection = max(map(int, match[1].split(","))) if match else 0
        low += field("low") * page_kib
        reserve += min(field("managed"), field("high") + protection) * page_kib
    file_lru = m["Active(file)"] + m["Inactive(file)"]
    reclaimable = m.get("KReclaimable", m["SReclaimable"])
    residual = m["MemTotal"] - m["MemFree"] - file_lru - reclaimable
    actual = m["MemTotal"] - m["MemAvailable"]
    reconstructed = max(0, residual + reserve + min(file_lru // 2, low) + min(reclaimable // 2, low))
    rows, unavailable = process_pss(detailed=detailed)
    return {
        "hostname": os.uname().nodename,
        "effective_uid": os.geteuid(),
        "identity": identity,
        "timestamp": timestamp,
        "uptime_s": uptime,
        "monotonic_ns": started,
        "vm_tunables": tunables,
        "vmstat": {k: v for k, v in vmstat.items()
                   if k.startswith(("pswp", "allocstall", "pgmajfault", "pgscan_direct"))},
        "profiling": {
            "enabled": optional_text("/proc/sys/vm/mem_profiling"),
            "compressed": optional_text("/proc/sys/vm/mem_profiling_compressed"),
        },
        "swap_devices": Path("/proc/swaps").read_text().splitlines()[1:],
        "meminfo_kib": m,
        "effective_used_mib": round(actual / 1024, 2),
        "non_cache_residual_mib": round(residual / 1024, 2),
        "estimated_reserve_mib": round(reserve / 1024, 2),
        "estimated_low_watermarks_mib": round(low / 1024, 2),
        "reconstruction_error_mib": round((actual - reconstructed) / 1024, 2),
        "pressure": pressure,
        "pss_unavailable_or_exited": unavailable,
        "pss_scope": "readable processes only; not whole-system RAM",
        "processes": sorted(rows, key=lambda x: x["pss_kib"], reverse=True),
        "capture_duration_ms": round((time.monotonic_ns() - started) / 1e6, 2),
    }



def task_stat(text):
    # comm can contain whitespace and closing parentheses; use the last delimiter.
    fields = text[text.rfind(")") + 2:].split()
    return int(fields[19]), int(fields[11]) + int(fields[12])


def scheduler_sample(proc=Path("/proc")):
    started = time.monotonic_ns()
    tasks = {}
    missed = 0
    for directory in proc.iterdir():
        if not directory.name.isdigit():
            continue
        try:
            fd = os.open(directory, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
        except OSError:
            missed += 1
            continue
        try:
            cg = next((x[3:] for x in read_at(fd, "cgroup").splitlines()
                       if x.startswith("0::")), None)
            taskfd = os.open("task", os.O_RDONLY | os.O_DIRECTORY, dir_fd=fd)
            try:
                for tid in os.listdir(taskfd):
                    if not tid.isdigit():
                        continue
                    try:
                        tfd = os.open(tid, os.O_RDONLY | os.O_DIRECTORY, dir_fd=taskfd)
                        try:
                            start, ticks = task_stat(read_at(tfd, "stat"))
                            status = read_at(tfd, "status")
                            switches = dict(re.findall(
                                r"^(voluntary_ctxt_switches|nonvoluntary_ctxt_switches):\s+(\d+)",
                                status, re.M))
                            if len(switches) != 2:
                                missed += 1
                                continue
                            tasks[(int(tid), start)] = {
                                "cgroup": cg,
                                "cpu_ticks": ticks,
                                **{key: int(value) for key, value in switches.items()},
                            }
                        finally:
                            os.close(tfd)
                    except (OSError, ValueError, IndexError):
                        missed += 1
            finally:
                os.close(taskfd)
        except OSError:
            missed += 1
        finally:
            os.close(fd)
    stat = dict(line.split(maxsplit=1) for line in (proc / "stat").read_text().splitlines()
                if " " in line)
    # Root cpu.stat uses global per-CPU accounting, not the non-root
    # cgroup execution-runtime accumulator. /proc/stat is the system source.
    groups = {task["cgroup"] for task in tasks.values()} - {"/", None}
    cgroup_cpu = cgroup_counters(groups, "cpu.stat")
    return {
        "started_ns": started,
        "finished_ns": time.monotonic_ns(),
        "tasks": tasks,
        "unavailable": missed,
        "system_ctxt": int(stat["ctxt"]),
        "cgroup_cpu": cgroup_cpu,
        "schedstat": schedstat_wakeups(proc),
        "system_cpu_ticks": [int(x) for x in stat["cpu"].split()],
        "pressure": {k: optional_text(proc / "pressure" / k) for k in ("cpu", "memory", "io")},
    }


def cgroup_counters(groups, filename, root=Path("/sys/fs/cgroup")):
    result = {}
    for group in groups:
        if not group or ".." in Path(group).parts:
            continue
        try:
            directory = root / group.lstrip("/")
            inode = directory.stat().st_ino
            text = (directory / filename).read_text()
            fields = {k: int(v) for k, v in (line.split() for line in text.splitlines())}
            if directory.stat().st_ino == inode:
                result[group] = {"inode": inode, "counters": fields}
        except (OSError, ValueError):
            continue
    return result


def schedstat_wakeups(proc):
    # CPU field 5 is try_to_wake_up accounting (not the tracepoint event count).
    if optional_text(proc / "sys/kernel/sched_schedstats") != "1":
        return None
    raw = optional_text(proc / "schedstat")
    if raw is None:
        return None
    rows = {}
    for line in raw.splitlines():
        fields = line.split()
        if fields and re.fullmatch(r"cpu[0-9]+", fields[0]) and len(fields) == 10:
            rows[fields[0]] = int(fields[5])
    return rows or None


def wakeup_delta(before, after):
    a, b = before.get("schedstat"), after.get("schedstat")
    if not a or not b or a.keys() != b.keys() or any(b[k] < a[k] for k in a):
        return None
    return sum(b[k] - a[k] for k in a)


def cgroup_cpu_delta(before, after):
    a, b = before.get("cgroup_cpu", {}), after.get("cgroup_cpu", {})
    result = {}
    for group in (a.keys() & b.keys()) - {"/"}:
        first, last = a[group], b[group]
        if first["inode"] != last["inode"]:
            continue
        delta = {k: last["counters"][k] - first["counters"][k]
                 for k in first["counters"].keys() & last["counters"].keys()}
        if delta and min(delta.values()) >= 0:
            result[group] = delta
    return result


def group_activity(before, after, hz):
    a, b = before["tasks"], after["tasks"]
    elapsed = (after["started_ns"] - before["started_ns"]) / 1e9
    groups = {}
    matched = migrated = invalid = 0
    keys = ("cpu_ticks", "voluntary_ctxt_switches", "nonvoluntary_ctxt_switches")
    for task in a.keys() & b.keys():
        first, last = a[task], b[task]
        if first["cgroup"] != last["cgroup"]:
            migrated += 1
            continue
        delta = {k: last[k] - first[k] for k in keys}
        if min(delta.values()) < 0:
            invalid += 1
            continue
        matched += 1
        group = groups.setdefault(last["cgroup"] or "(unknown)",
                                  dict.fromkeys(keys, 0))
        for k, value in delta.items():
            group[k] += value
    for group in groups.values():
        group["cpu_seconds"] = group.pop("cpu_ticks") / hz
        group["cpu_one_core_percent"] = group["cpu_seconds"] / elapsed * 100
        group["context_switches_per_second"] = (
            group["voluntary_ctxt_switches"] + group["nonvoluntary_ctxt_switches"]) / elapsed
    matched_switches = sum(g["voluntary_ctxt_switches"] + g["nonvoluntary_ctxt_switches"]
                           for g in groups.values())
    # /proc/stat guest fields are already included in user/nice.
    cpu = [b-a for a, b in zip(before["system_cpu_ticks"][:8], after["system_cpu_ticks"][:8])]
    return {
        "elapsed_s": elapsed, "matched_threads": matched,
        "new_threads": len(b.keys() - a.keys()), "exited_threads": len(a.keys() - b.keys()),
        "migrated_threads": migrated, "invalid_counter_threads": invalid,
        "unavailable_before": before["unavailable"], "unavailable_after": after["unavailable"],
        "sample_duration_ms": [(s["finished_ns"]-s["started_ns"])/1e6 for s in (before, after)],
        "system_context_switches": after["system_ctxt"] - before["system_ctxt"],
        "matched_thread_context_switches": matched_switches,
        "system_cpu_tick_hz": hz,
        "system_cpu_ticks_delta": dict(zip(
            ("user","nice","system","idle","iowait","irq","softirq","steal"), cpu)),
        "matched_thread_cgroups": groups,
        "nonroot_cgroup_cpu_stat_delta": cgroup_cpu_delta(before, after),
        "schedstat_try_to_wake_up_delta": wakeup_delta(before, after),
        "pressure_before": before["pressure"], "pressure_after": after["pressure"],
        "scope": {
            "matched_thread_cgroups": "Endpoint-matched threads only; new/exited/migrated threads excluded. Not total cgroup activity.",
            "nonroot_cgroup_cpu_stat_delta": "Stable observed non-root cgroups; usage/user/system include descendants and short-lived tasks charged to them. Other cpu.stat fields have their native semantics. Do not sum ancestors and descendants.",
            "system": "/proc/stat includes all tasks; sampling is not atomic with cgroup or thread counters.",
        },
    }


def group_memory(rows):
    groups = {}
    for row in rows:
        groups.setdefault(row.get("cgroup") or "(unknown)", []).append(row)
    return {group: memory_totals(members) for group, members in groups.items()}


def memory_totals(rows):
    keys = ("pss_kib", "uss_kib", "rss_kib", "pss_anon_kib", "swap_pss_kib", "threads")
    return {"processes": len(rows), **{
        key: sum(row[key] for row in rows) if all(key in row for row in rows) else None
        for key in keys
    }}


def command_output(args, timeout=15):
    try:
        result = subprocess.run(args, capture_output=True, text=True, errors="replace", timeout=timeout,
                                env={**os.environ, "LC_ALL": "C", "SYSTEMD_COLORS": "0"})
        return {"exit_code": result.returncode, "stdout": result.stdout, "stderr": result.stderr}
    except (OSError, subprocess.TimeoutExpired) as error:
        return {"error": str(error)}


def unit_inventory(prefix):
    listing = command_output(prefix + ["list-units", "--all", "--type=service,socket,timer,path",
                                       "--plain", "--no-legend", "--no-pager"])
    if listing.get("exit_code") != 0:
        return listing
    names = [line.split()[0] for line in listing["stdout"].splitlines()
             if line.split() and line.split()[0].endswith((".service", ".socket", ".timer", ".path"))]
    if not names:
        return {"units": []}
    props = "Id,LoadState,ActiveState,SubState,UnitFileState,Triggers,TriggeredBy,Type,BusName,ControlGroup,MainPID,FragmentPath,DropInPaths,Listen,ActiveEnterTimestampMonotonic,InactiveExitTimestampMonotonic,NRestarts"
    details = command_output(prefix + ["show", "--no-pager", "--property=" + props, *names])
    if details.get("exit_code") != 0:
        return details
    return {"units": [dict(line.split("=", 1) for line in section.splitlines() if "=" in line)
                      for section in details["stdout"].strip().split("\n\n") if section.strip()]}


def user_manager():
    prefix = session_prefix(selected_user())
    if prefix is None:
        return {"error": "Run from the desktop user via sudo to inventory its user manager."}
    return unit_inventory(prefix + ["systemctl", "--user"])


def jay_inventory(binary, display):
    """Query the running compositor, never the root user's Wayland socket."""
    if not display:
        return {"unavailable": "WAYLAND_DISPLAY not set"}
    if not re.fullmatch(r"[A-Za-z0-9_-]+", display):
        return {"unavailable": "Unsupported Wayland socket name"}
    if not binary or not os.path.isabs(binary):
        return {"unavailable": "Jay executable not found"}
    prefix = session_prefix(selected_user())
    if prefix is None:
        return {"unavailable": "Run from the desktop user via sudo"}
    prefix += ["WAYLAND_DISPLAY=" + display, binary, "--json", "--all-json-fields"]
    queries = {
        "version": ["version"], "pid": ["pid"], "graphics": ["randr", "show"],
        "input": ["input", "show"], "idle": ["idle", "status"],
        "xwayland": ["xwayland", "status"],
        "color_management": ["color-management", "status"],
    }
    result = {"display": display, "queries": {}}
    for name, args in queries.items():
        value = command_output(prefix + args, timeout=4)
        if value.get("exit_code") != 0:
            result["queries"][name] = value
            # Avoid six additional failed socket connections outside a session.
            if name == "pid":
                break
            continue
        try:
            rows = [json.loads(line) for line in value["stdout"].splitlines() if line.strip()]
            if not rows:
                raise ValueError("Empty JSONL")
            result["queries"][name] = {"records": rows}
        except (ValueError, KeyError) as error:
            result["queries"][name] = {"error": "Invalid Jay JSONL: " + str(error)}
    return result


WAKEUP_EVENTS = ("sched:sched_wakeup", "sched:sched_wakeup_new")


def collect_wakeups(perf_bin, seconds):
    # perf can exit zero while emitting <not supported> or <not counted>.
    # A requested audit succeeds only with both actual event counts.
    if not Path(perf_bin).is_absolute():
        raise ValueError("perf executable must be an absolute path")
    result = command_output([perf_bin, "stat", "-a", "--no-big-num", "--no-scale",
                             "-x,", "--log-fd", "1", "-e", ",".join(WAKEUP_EVENTS),
                             "--", "sleep", str(seconds)], timeout=seconds + 15)
    if result.get("exit_code") != 0:
        raise ValueError("perf failed: " + (result.get("error") or result.get("stderr")
                                            or f"exit {result.get('exit_code')}").strip())
    counts = {}
    for line in result.get("stdout", "").splitlines():
        fields = [field.strip() for field in line.split(",")]
        if len(fields) < 3 or fields[2] not in WAKEUP_EVENTS:
            continue
        event = fields[2]
        if event in counts or not fields[0].isdigit():
            raise ValueError(f"invalid perf count for {event}: {fields[0]}")
        if len(fields) < 5 or not re.fullmatch(r"100(?:\.0+)?", fields[4]):
            raise ValueError(f"incomplete perf scheduling for {event}")
        counts[event] = int(fields[0])
    if counts.keys() != set(WAKEUP_EVENTS):
        raise ValueError("perf omitted requested wakeup tracepoints")
    return {"counts": counts, "scope": "system-wide", "requested_seconds": seconds}


def audit(seconds, perf_bin=None, jay_binary=None, jay_display=None):
    before = scheduler_sample()
    if perf_bin is not None:
        wakeup_result = collect_wakeups(perf_bin, seconds)
    else:
        time.sleep(seconds)
        wakeup_result = None
    after = scheduler_sample()
    result = snapshot(detailed=True)
    result["audit_schema_version"] = 4
    result["memory_totals"] = memory_totals(result["processes"])
    result["memory_by_cgroup"] = group_memory(result["processes"])
    result["cgroup_memory_stat"] = cgroup_counters(result["memory_by_cgroup"], "memory.stat")
    result["activity"] = group_activity(before, after, os.sysconf("SC_CLK_TCK"))
    result["wakeups"] = wakeup_result
    result["units"] = {"system": unit_inventory(["systemctl"]), "user": user_manager()}
    result["capability_paths"] = collect_paths(command_output, result["processes"])
    result["unit_activation_transitions"] = {name: activation_transitions(data) for name, data in result["units"].items()}
    result["jay"] = jay_inventory(jay_binary, jay_display)
    result["measurement_notes"] = [
        "I/O PSI retained as telemetry, excluded from neko5 optimization gate.",
        "Memory capture follows the scheduler window; not atomic; collector included.",
        "PSS sums readable userspace mappings only; USS is private clean/dirty plus private hugetlb.",
        "Wakeups, when requested, are system-wide tracepoint event counts, not per-cgroup.",
        "schedstat wakeup accounting is reported only when already enabled; null is unavailable.",
        "Non-root cpu.stat usage/user/system and memory.stat are hierarchical; do not sum parent and child.",
        "Thread endpoint deltas omit churn; matched context switches are reported separately from system totals.",
        "Null totals mean a constituent field was unavailable; never interpret as zero.",
        "Unit inventory covers loaded units, not all installed D-Bus activators.",
        "Command lines and environment variables of userspace processes are intentionally not collected.",
        "Jay queries run as the desktop user after the measurement window. No client titles, seat events or Wayland traces are collected.",
        "Review device identifiers, cgroups and unit names before sharing.",
        "Protocol edges are an after-window snapshot. Unit transition times are not end-to-end client readiness.",
    ]
    return result


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--audit", action="store_true")
    mode.add_argument("--jay-only", action="store_true")
    mode.add_argument("--paths-only", action="store_true")
    parser.add_argument("--jay-bin")
    parser.add_argument("--jay-display")
    parser.add_argument("--seconds", type=int, default=10)
    parser.add_argument("--wakeups", metavar="ABSOLUTE_PERF", help="Require both system-wide scheduler wakeup tracepoints")
    args = parser.parse_args()
    if not 1 <= args.seconds <= 300 or (args.wakeups and not args.audit):
        parser.error("seconds must be 1..300; wakeups requires --audit")
    if args.jay_only:
        if os.geteuid() == 0:
            result = jay_inventory(args.jay_bin, args.jay_display)
        else:
            result = jay_inventory(args.jay_bin or shutil.which("jay"),
                                   args.jay_display or os.environ.get("WAYLAND_DISPLAY"))
    elif args.paths_only:
        result = collect_paths(command_output)
    elif args.audit:
        try:
            result = audit(args.seconds, args.wakeups, args.jay_bin, args.jay_display)
        except ValueError as error:
            parser.exit(1, f"desktop audit failed: {error}\n")
    else:
        result = snapshot()
    print(json.dumps(result, indent=2))


if __name__ == "__main__":
    main()
