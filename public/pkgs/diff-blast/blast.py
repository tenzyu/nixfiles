#!@python@ -I
"""Find affected callers and tests in the current checkout for a Git diff."""
import argparse
from collections import defaultdict
import json
import os
from pathlib import Path
import re
import subprocess
import sys

sys.path.insert(0, "@checkout@")
from checkout import checkout_root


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


def clip(text, limit):
    return text.encode()[:limit].decode(errors="ignore")


def changed_symbols(patch):
    declarations = {"+": [], "-": []}
    contexts = []
    assignments = {"+": [], "-": []}
    declaration = re.compile(
        r"(?:(?:pub|export|default|async)[ \t]+)*"
        r"(?:def|fn|function|class|const|let|var)[ \t]+([^\W\d]\w*)"
    )
    assignment = re.compile(r"(?:\{[ \t]*)?([\w.-]+)[ \t]*:?=(?![=>])")
    for line in patch.splitlines():
        if line.startswith("@@ "):
            match = declaration.match(line.partition(" @@ ")[2].lstrip(" \t"))
            if match:
                contexts.append(match[1])
        elif line.startswith(("+", "-")):
            change = line[1:].lstrip(" \t")
            if match := declaration.match(change):
                declarations[line[0]].append(match[1])
            elif match := assignment.match(change):
                assignments[line[0]].append(match[1])
    ranked = declarations["+"] + declarations["-"] + contexts + assignments["+"] + assignments["-"]
    return list(dict.fromkeys(ranked))


def path_summary(scope, paths, limit):
    if len(paths) == 1:
        return clip(f"{scope}: {paths[0]}", limit)
    prefix = f"{scope} ({len(paths)} paths): "
    for count in range(min(8, len(paths)), 0, -1):
        omitted = len(paths) - count
        suffix = f" (+{omitted} omitted)" if omitted else ""
        names = ", ".join(paths[:count])
        available = limit - len((prefix + suffix).encode())
        if len(names.encode()) <= available:
            return prefix + names + suffix
    if available > 3:
        return prefix + clip(paths[0], available - 3) + "…" + suffix
    return clip(f"{scope}: " + ", ".join(paths[:2]), limit)


def graph_callers(paths, symbols, depth):
    result = run("@graphify-index@", "--cached-only")
    if result.returncode:
        reason = result.stderr.strip()
        return [], "Graphify " + (reason if reason in {"cold", "busy", "stale"} else "unavailable")
    return list(callers(json.loads(result.stdout), paths, set(symbols), depth)), ""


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
    symbols = changed_symbols(patch)
    scope = args.revision or ("Staged" if args.staged else "Unstaged")
    budget = args.budget
    lines = [
        path_summary(scope, paths, max(48, budget // 4)),
        clip("Symbols: " + ", ".join(symbols[:20]), budget // 6),
        "Current checkout hints:",
    ]
    try:
        affected, error = graph_callers(paths, symbols, args.depth)
    except (OSError, ValueError, KeyError):
        affected, error = [], "Graphify unavailable"
    if error:
        lines.append(error)
    names = {Path(path).stem.lower() for path in paths}
    callers_set = {path for _, path in affected}
    tests = [p for p in git("ls-files", "-z").split("\0") if re.search(r"test|spec", p, re.I)
             and (any(name in p.lower() for name in names) or p in callers_set)]
    lines.append(clip("Tests: " + ", ".join(tests[:8]), budget // 6))
    prefix = "\n".join(lines) + "\n"
    heading = "CCE (current checkout):\n"
    remaining = budget - len((prefix + heading).encode())
    if remaining <= 0:
        sys.stdout.write(clip(prefix, budget))
        return
    if affected:
        hints = "\n".join(f"Caller +{hop}: {path}" for hop, path in affected[:20])
        prefix += clip(hints, remaining * 2 // 3) + "\n"
    query = " ".join(symbols[:8] + paths[:4] + ["tests"])
    result = run("@cce-search@", "--cached-only", "--top-k", "4", "--", query)
    if result.returncode:
        chunks = f"cce-search failed ({result.returncode})\n"
    else:
        chunks = "\n".join(line for line in result.stdout.splitlines() if line.strip() and query not in line) + "\n"
    sys.stdout.write(clip(prefix + heading + chunks, budget))


if __name__ == "__main__":
    main()
