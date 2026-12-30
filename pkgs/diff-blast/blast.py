#!@python@ -I
"""Find affected callers and tests in the current checkout for a Git diff."""
import argparse
from collections import defaultdict
import fcntl
import json
import os
from pathlib import Path
import re
import subprocess
import sys

sys.path.insert(0, "@checkout@")
from checkout import checkout


def git(*args):
    return subprocess.check_output(["@git@", *args]).decode(errors="replace")


def callers(graph, files, symbols, depth):
    nodes = {node["id"]: node.get("source_file") for node in graph["nodes"]}
    # Rank edges to changed symbols before file-level import hints.
    direct = {n["id"] for n in graph["nodes"] if n.get("source_file") in files
              and n.get("label", "").split("(")[0] in symbols}
    priority = set()
    reverse = defaultdict(set)
    for link in graph["links"]:
        src, dst = nodes.get(link["source"]), nodes.get(link["target"])
        if src and dst and src != dst:
            reverse[dst].add(src)
            if link["target"] in direct:
                priority.add(src)
    seen = set(files)
    for hop in range(1, depth + 1):
        files = {src for name in files for src in reverse[name]} - seen
        seen.update(files)
        for path in sorted(files, key=lambda p: (p not in priority, p)):
            yield hop, path


def run(*args):
    result = subprocess.run(args, capture_output=True, text=True, errors="replace")
    if result.returncode:
        return f"{args[0]} failed ({result.returncode})"
    return result.stdout


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--staged", action="store_true")
    mode.add_argument("revision", nargs="?", help="BASE..HEAD")
    parser.add_argument("--depth", choices=(1, 2), type=int, default=2)
    parser.add_argument("--budget", type=int, default=1600, help="conservative UTF-8 byte ceiling")
    args = parser.parse_args()
    if args.budget < 1:
        parser.error("budget must be positive")
    os.umask(0o077)
    os.chdir(git("rev-parse", "--show-toplevel").rstrip("\n"))
    diff = ["diff", "--no-ext-diff", "--no-textconv", "--no-renames"]
    if args.staged:
        diff.append("--cached")
    elif args.revision:
        if not args.revision.endswith("..HEAD"):
            parser.error("expected BASE..HEAD")
        base = git("rev-parse", "--verify", "--end-of-options", args.revision[:-6] + "^{commit}").strip()
        diff.extend([base, "HEAD"])
    paths = git(*diff, "--name-only", "-z", "--").split("\0")[:-1]
    if not paths:
        return
    patch = git(*diff, "-U0", "--")
    symbols = list(dict.fromkeys(re.findall(
        r"^(?:@@ .*? @@ |[+-](?![+-]))\s*(?:(?:pub|export|async|def|fn|function|class|const|let|var)\s+)*([\w.]+)",
        patch, re.M)))
    lines = ["Changed: " + ", ".join(paths), "Symbols: " + ", ".join(symbols[:20])]
    _, home = checkout("@git@", "graphify")
    status = run("@graphify-index@")
    affected = []
    if status:
        lines.append(status)
    elif (home / "graph.json").exists():
        with (home / "lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_SH)
            affected = list(callers(json.loads((home / "graph.json").read_text()), paths, set(symbols), args.depth))
    names = {Path(path).stem.lower() for path in paths}
    callers_set = {path for _, path in affected}
    tests = [p for p in git("ls-files", "-z").split("\0") if re.search(r"test|spec", p, re.I)
             and (any(name in p.lower() for name in names) or p in callers_set)]
    lines.append("Tests: " + ", ".join(tests[:8]))
    lines.extend(f"Caller +{hop}: {path}" for hop, path in affected[:20])
    query = " ".join(symbols[:8] + paths[:4] + ["tests"])
    chunks = run("@cce-search@", "--top-k", "4", "--", query)
    # A byte upper bound also covers non-ASCII code and uncommon identifiers.
    prefix = "\n".join(lines).encode()[:args.budget * 2 // 3]
    result = prefix + b"\nCCE:\n" + chunks.encode()
    sys.stdout.write(result[:args.budget].decode(errors="ignore"))


if __name__ == "__main__":
    main()
