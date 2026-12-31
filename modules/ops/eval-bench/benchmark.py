"""Measure Nix evaluation on Linux. Cold disables Nix's evaluation cache.

Warm repeats a cold target with the evaluation cache enabled. The attribute
projection can still require evaluation. Neither run flushes the OS page cache
or downloads a fresh copy of locked inputs by design.
"""

import argparse
from contextlib import contextmanager
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time


NEKO5 = """
  let host = hosts.neko5.config;
  in {
    neko5 = host.system.build.toplevel.drvPath;
    neko5-kernel = host.boot.kernelPackages.kernel.drvPath;
    neko5-recovery = host.specialisation.neko5-recovery.configuration.system.build.toplevel.drvPath;
    neko5-rescue = host.specialisation.neko5-rescue.configuration.system.build.toplevel.drvPath;
  }
"""
NEKO7 = "{ neko7 = hosts.neko7.config.system.build.toplevel.drvPath; }"
TARGETS = {
    "neko5": (".#nixosConfigurations", f"hosts: {NEKO5}"),
    "neko7": (".#nixosConfigurations", f"hosts: {NEKO7}"),
    "hosts": (".#nixosConfigurations", f"hosts: ({NEKO5}) // {NEKO7}"),
    "validation": (
        ".#checks.x86_64-linux.validation.drvPath", "drv: { validation = drv; }",
    ),
}
HOST_PATHS = {
    "neko5": {"neko5", "neko5-kernel", "neko5-recovery", "neko5-rescue"},
    "neko7": {"neko7"},
}
MUTATIONS = {
    "neko5-local": ("modules/hosts/neko5/configuration.nix", "  system.stateVersion", ["neko5"]),
    "neko7-local": ("modules/hosts/neko7/configuration.nix", "  system.stateVersion", ["neko7"]),
    "shared-time": ("modules/features/time.nix", "      time.timeZone", ["neko5", "neko7"]),
}


def git(repo, *args):
    return subprocess.check_output(["git", *args], cwd=repo, text=True).strip()


@contextmanager
def worktree(repo, revision):
    with tempfile.TemporaryDirectory(prefix="eval-bench-") as directory:
        checkout = Path(directory) / "checkout"
        git(repo, "worktree", "add", "--quiet", "--detach", str(checkout), revision)
        try:
            yield checkout
        finally:
            git(repo, "worktree", "remove", "--force", str(checkout))


@contextmanager
def mutation(repo, path, anchor):
    path = repo / path
    original = path.read_text()
    if original.count(f"\n{anchor}") != 1:
        raise ValueError(f"cannot locate unique mutation anchor {anchor!r} in {path}")
    indent = anchor[:len(anchor) - len(anchor.lstrip())]
    probe = f'{indent}environment.variables.NIXFILES_EVAL_BENCH = "synthetic";'
    try:
        path.write_text(original.replace(f"\n{anchor}", f"\n{probe}\n{anchor}", 1))
        yield
    finally:
        path.write_text(original)


def evaluate(repo, revision, target, mode):
    installable, projection = TARGETS[target]
    command = [
        "nix", "eval", "--json", "--no-write-lock-file",
        "--option", "allow-import-from-derivation", "false",
        "--option", "eval-cache", "false" if mode == "cold" else "true",
        installable, "--apply", projection,
    ]
    with tempfile.TemporaryDirectory(prefix="eval-bench-stats-") as directory:
        stats_path = Path(directory) / "stats.json"
        env = dict(os.environ, NIX_SHOW_STATS="1", NIX_SHOW_STATS_PATH=str(stats_path))
        with tempfile.TemporaryFile() as output:
            start = time.perf_counter_ns()
            with subprocess.Popen(command, cwd=repo, env=env, stdout=output) as child:
                _, status, usage = os.wait4(child.pid, 0)
                child.returncode = os.waitstatus_to_exitcode(status)
                elapsed = time.perf_counter_ns() - start
            output.seek(0)
            drv_paths = json.load(output) if child.returncode == 0 else {}
        stats = json.loads(stats_path.read_text()) if stats_path.exists() else None
    record = {
        "revision": revision,
        "mode": mode,
        "target": target,
        "elapsedMs": round(elapsed / 1_000_000),
        "peakRssKiB": usage.ru_maxrss,
        "nixStats": stats,
        "drvPaths": drv_paths,
    }
    if child.returncode:
        record["exitCode"] = child.returncode
    return record


def compare(baseline, edited, expected):
    if baseline.keys() != edited.keys():
        raise ValueError("mutation changed the benchmark target set")
    changed = sorted(name for name in baseline if baseline[name] != edited[name])
    hosts = sorted(host for host, paths in HOST_PATHS.items() if paths.intersection(changed))
    toplevels = sorted(host for host in HOST_PATHS if host in changed)
    return {
        "changedDrvPaths": {name: {"before": baseline[name], "after": edited[name]} for name in changed},
        "changedHosts": hosts,
        "expectedHosts": expected,
        "matchesExpected": hosts == toplevels == expected,
    }


def collect(repo, revision, targets, blast_radius):
    records = []
    for target in targets:
        for mode in ("cold", "warm"):
            records.append(evaluate(repo, revision, target, mode))
    if not blast_radius:
        return records
    baseline = next(row for row in records if row["mode"] == "cold" and row["target"] == "hosts")
    if "exitCode" in baseline:
        return records
    for name, (path, anchor, expected) in MUTATIONS.items():
        with mutation(repo, path, anchor):
            row = evaluate(repo, revision, "hosts", "cold")
        row["mutation"] = name
        if "exitCode" not in row:
            row.update(compare(baseline["drvPaths"], row["drvPaths"], expected))
        records.append(row)
    return records


def table(records):
    rows = [("Target", "Mode", "Elapsed ms", "Peak RSS KiB", "Changed derivations", "Result")]
    for row in records:
        changes = ""
        result = f"exit {row['exitCode']}" if "exitCode" in row else ""
        if "matchesExpected" in row:
            changes = ", ".join(row["changedDrvPaths"]) or "none"
            result = "expected" if row["matchesExpected"] else "unexpected"
        rows.append((
            row.get("mutation", row["target"]), row["mode"], str(row["elapsedMs"]),
            str(row["peakRssKiB"]), changes, result,
        ))
    widths = [max(map(len, column)) for column in zip(*rows)]
    return "\n".join("  ".join(value.ljust(width) for value, width in zip(row, widths)).rstrip() for row in rows)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", default=".", help="checkout to measure")
    parser.add_argument("--target", choices=TARGETS, action="append", help="limit baseline targets (repeatable)")
    parser.add_argument("--output", type=Path, help="write JSON to a file instead of stdout")
    mutations = parser.add_mutually_exclusive_group()
    mutations.add_argument("--blast-radius", action="store_true", help="test isolated edits in a detached worktree")
    mutations.add_argument("--no-mutations", action="store_true", help="measure the current checkout (default)")
    args = parser.parse_args()
    try:
        repo = Path(git(Path(args.repo), "rev-parse", "--show-toplevel"))
        revision = git(repo, "rev-parse", "HEAD")
        dirty = bool(git(repo, "status", "--porcelain", "--untracked-files=no"))
        targets = list(dict.fromkeys(args.target or TARGETS))
        if args.blast_radius:
            if dirty:
                parser.error("--blast-radius requires a clean tracked tree")
            if "hosts" not in targets:
                targets.append("hosts")
            with worktree(repo, revision) as checkout:
                records = collect(checkout, revision, targets, blast_radius=True)
        else:
            records = collect(repo, revision, targets, blast_radius=False)
        result = json.dumps({"dirty": dirty, "records": records}, indent=2, sort_keys=True) + "\n"
        if args.output:
            args.output.write_text(result)
        else:
            sys.stdout.write(result)
        print(table(records), file=sys.stderr)
        if any("exitCode" in row for row in records):
            return 1
        if any(row.get("matchesExpected") is False for row in records):
            return 2
        return 0
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        parser.exit(1, f"eval-bench: {error}\n")


if __name__ == "__main__":
    sys.exit(main())
