"""Full kernel replay observations. Never export raw compiler traces."""
from collections import Counter
import filecmp
import json
from pathlib import Path
import re
import subprocess
import sys


def modules(root):
    return {p.relative_to(root) for p in (root / "public/lib/modules").glob("*/kernel/**/*.ko*")
            if p.is_file()}


def check_modules(root, reference):
    paths = modules(root)
    if not paths or paths != modules(reference):
        raise ValueError("Installed module sets differ or are empty")
    for path in sorted(paths):
        if not filecmp.cmp(root / path, reference / path, shallow=False):
            raise ValueError(f"Module differs: {path}")
    return len(paths)


def classify(call, raw, ccache):
    def entry(field):
        key = call.get(field, "")
        if re.fullmatch("[0-9a-f]{40}", key):
            return raw / key[:2] / key[2:]
        return None

    result = entry("Result key")
    if result is None:
        return "no_result_key"
    if result.is_file():
        return "result_present_but_missed"
    manifest = entry("Manifest key")
    if manifest is None:
        return "no_manifest_key"
    if not manifest.is_file():
        return "both_keys_absent"
    text = subprocess.check_output([ccache, "--inspect", manifest], text=True)
    keys = re.findall(r"^\s+Key: ([0-9a-f]{40})$", text, re.M)
    if not keys:
        return "unresolved_manifest"
    if call["Result key"] in keys:
        return "manifest_points_to_missing_result"
    return "different_result_for_manifest"


def breakdown(log, raw, ccache, expected):
    pending = {}
    counts = Counter()
    sources = Counter()
    with log.open(errors="replace") as stream:
        for line in stream:
            match = re.match(r"^\[[^ ]+ +(\d+) *\] (Command line|Source file|Manifest key|Result key|Result): (.*)$", line)
            if not match:
                continue
            pid, field, value = match.groups()
            if field == "Command line":
                pending[pid] = {}
            call = pending.setdefault(pid, {})
            if field == "Result" and value == "cache_miss":
                counts[classify(call, raw, ccache)] += 1
                sources[call.get("Source file", "unknown")] += 1
            elif field != "Command line":
                call[field] = value
    if counts.total() != expected:
        raise ValueError(f"Trace covers {counts.total()} of {expected} misses")
    return {"miss_classes": counts, "miss_sources": sources}


def summarize(tmp, ccache):
    stats = dict(line.split() for line in (tmp / "counters").read_text().splitlines())
    direct, preprocessed, misses, remote = (
        int(stats[k]) for k in ("direct_cache_hit", "preprocessed_cache_hit",
                                "cache_miss", "remote_storage_hit"))
    hits = direct + preprocessed
    if not remote or remote > hits or int(stats["remote_storage_error"]):
        raise ValueError("No usable remote cache evidence")
    report = dict(cacheable=hits + misses, direct=direct, preprocessed=preprocessed,
                  remote_hits=remote, misses=misses, hit_percent=100 * hits / (hits + misses))
    if (tmp / "ccache.log").exists():
        report.update(breakdown(tmp / "ccache.log", tmp / "snapshot/raw", ccache, misses))
    return report


if __name__ == "__main__":
    tmp, ccache, root, reference, start, compiled, packed = sys.argv[1:]
    data = summarize(Path(tmp), ccache)
    data["modules_checked"] = check_modules(Path(root), Path(reference))
    if "miss_classes" not in data:
        data.update(kbuild_seconds=float(compiled) - float(start),
                    post_build_seconds=float(packed) - float(compiled))
    print(json.dumps(data, indent=2, sort_keys=True))
