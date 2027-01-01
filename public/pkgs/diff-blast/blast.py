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
from checkout import cache_dir, checkout_root


def git(*args):
    return subprocess.check_output(["@git@", *args]).decode(errors="replace")


def callers(graph, files, symbols, depth):
    changed_files = set(files)
    nodes = {node["id"]: node.get("source_file") for node in graph["nodes"]}
    changed_symbol_ids = {
        node["id"] for node in graph["nodes"]
        if node.get("source_file") in changed_files and node.get("label", "").split("(")[0] in symbols
    }
    symbol_callers = set()
    reverse = defaultdict(set)
    for link in graph["links"]:
        src, dst = nodes.get(link["source"]), nodes.get(link["target"])
        if src and dst and src != dst:
            reverse[dst].add(src)
            if link["target"] in changed_symbol_ids:
                symbol_callers.add(src)
    frontier = changed_files
    seen = changed_files.copy()
    for hop in range(1, depth + 1):
        frontier = {src for name in frontier for src in reverse[name]} - seen
        seen.update(frontier)
        for path in sorted(frontier, key=lambda p: (p not in symbol_callers, p)):
            yield hop, path


def run(*args):
    return subprocess.run(args, capture_output=True, text=True, errors="replace")


def main():
    revision_help = (
        "Use diff-blast BASE..HEAD (e.g. diff-blast HEAD~1..HEAD). "
        "Replace only BASE. Check that literal HEAD is the intended target "
        "or use git diff BASE TARGET for other endpoints."
    )
    parser = argparse.ArgumentParser(
        description=__doc__ + " Without arguments, inspect unstaged tracked edits.",
        epilog=revision_help,
    )
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument("--staged", action="store_true", help="inspect staged changes")
    mode.add_argument("revision", nargs="?", help="BASE..HEAD")
    parser.add_argument("--depth", choices=(1, 2), type=int, default=2)
    parser.add_argument("--budget", type=int, default=1600, help="conservative UTF-8 byte ceiling")
    args = parser.parse_args()
    if args.budget < 1:
        parser.error("budget must be positive")
    os.umask(0o077)
    root = checkout_root("@git@")
    os.chdir(root)
    diff = ["diff", "--no-ext-diff", "--no-textconv", "--no-renames"]
    if args.staged:
        diff.append("--cached")
    elif args.revision is not None:
        base, _, target = args.revision.partition("..")
        if not base or target != "HEAD":
            parser.error(revision_help)
        resolved = run("@git@", "rev-parse", "--verify", "--end-of-options", base + "^{commit}")
        if resolved.returncode:
            parser.error(f"Cannot resolve base {base!r}. {revision_help}")
        diff.extend([resolved.stdout.strip(), "HEAD"])
    paths = git(*diff, "--name-only", "-z", "--").split("\0")[:-1]
    if not paths:
        return
    patch = git(*diff, "-U0", "--")
    symbols = list(dict.fromkeys(re.findall(
        r"^(?:@@ .*? @@ |[+-](?![+-]))\s*(?:(?:pub|export|async|def|fn|function|class|const|let|var)\s+)*([\w.]+)",
        patch, re.M)))
    scope = args.revision or ("Staged" if args.staged else "Unstaged")
    lines = [f"{scope}: " + ", ".join(paths), "Symbols: " + ", ".join(symbols[:20])]
    lines.append("Current checkout hints:")
    home = cache_dir(root, "graphify", create=False)
    result = run("@graphify-index@")
    affected = []
    if result.returncode:
        lines.append(f"graphify-index failed ({result.returncode})")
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
    result = run("@cce-search@", "--top-k", "4", "--", query)
    chunks = f"cce-search failed ({result.returncode})" if result.returncode else result.stdout
    prefix = "\n".join(lines).encode()[:args.budget * 2 // 3]
    output = prefix + b"\nCCE (current checkout):\n" + chunks.encode()
    sys.stdout.write(output[:args.budget].decode(errors="ignore"))


if __name__ == "__main__":
    main()
