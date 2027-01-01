"""Read-only queries against evaluated flake outputs and tracked source files."""

import argparse
import json
from pathlib import Path
import re
import subprocess
import sys

from feature_graph import scope

HERE = Path(__file__).resolve().parent
ROOT = Path(subprocess.check_output(["git", "rev-parse", "--show-toplevel"], text=True).strip())
HOSTS = (HERE / "_inspect-hosts.nix").read_text()
FEATURE = (HERE / "_inspect-feature.nix").read_text()


def run(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()


def revision(ref):
    if ref == "WORKTREE":
        return "."
    sha = run("git", "rev-parse", "--verify", "--end-of-options", ref + "^{commit}")
    return f"git+{ROOT.as_uri()}?rev={sha}&allRefs=1"


def evaluate(ref, projection):
    return json.loads(run(
        "nix", "eval", "--json", "--no-update-lock-file",
        "--option", "allow-import-from-derivation", "false",
        f"{ref}#debug.flake", "--apply", projection,
    ))


def snapshot(ref):
    result = evaluate(ref, f"""flake: {{
      hosts = ({HOSTS}) flake.nixosConfigurations;
      features = map (row: {{ inherit (row) configuration scope user feature enabled; }})
        flake.featureInventory.features;
    }}""")
    data = {}
    for name, host in result["hosts"].items():
        data[f"system/{name}"] = host["system"]
        for user, drv in host["homes"].items():
            data[f"home/{name}/{user}"] = drv
        for item in host["claims"]:
            data[f"persist/{name}{item['path']}"] = item["owner"]
    for row in result["features"]:
        data[f"feature/{scope(row)}/{row['feature']}"] = "on" if row["enabled"] else "off"
    return data


def diff_config(base, target):
    left, right = revision(base), revision(target)
    before = snapshot(left)
    after = before if left == right else snapshot(right)
    print(f"{base} -> {target}")
    changes = 0
    for key in sorted(before.keys() | after.keys()):
        if before.get(key) == after.get(key):
            continue
        changes += 1
        print(f"{key}  {before.get(key, '-')} -> {after.get(key, '-')}")
    if not changes:
        print("No changes in system/home derivations, feature selections or persistent claims.")


def references(name, registered):
    token = r"[a-zA-Z0-9_'-]"
    match = re.compile(rf"(?<!{token}){re.escape(name)}(?!{token})")
    option = re.compile(r"\b(?:local\.)?features\.([a-zA-Z0-9_'-]+)\.enable\b")
    candidates = set()
    sources = set(registered)
    matches = subprocess.run(
        ["git", "grep", "-IlzF", "-e", name, "--"], cwd=ROOT, stdout=subprocess.PIPE, text=True,
    )
    if matches.returncode != 1:
        matches.check_returncode()
    for path in sorted(registered | set(filter(None, matches.stdout.split("\0")))):
        source = ROOT / path
        if source.is_symlink() or not source.is_file():
            continue
        lines = source.read_text(errors="replace").splitlines()
        hits = []
        for number, line in enumerate(lines, 1):
            if path in registered:
                candidates.update(option.findall(line))
            elif match.search(line):
                hits.append(str(number))
        if hits:
            sources.add(path)
            print(f"  {path}:{','.join(hits)}")
    if candidates - {name}:
        print("Other feature flags in registration files (possible dependencies)")
        print("  " + ", ".join(sorted(candidates - {name})))
    return sources


def claims_for(name, current, previous):
    print("Preservation declarations (matching owner, no disk inspection)")
    found = False
    for host in sorted(current.keys() | previous.keys()):
        now = current.get(host, [])
        old = previous.get(host, [])
        paths = {item["path"] for item in now + old if item["owner"] == name}
        for path in sorted(paths):
            found = True
            owners = {item["owner"] for item in now if
                      item["path"] == path or path.startswith(item["path"] + "/")
                      or item["path"].startswith(path + "/")}
            status = "current or overlapping: " + ", ".join(sorted(owners)) if owners else "no current claim"
            if host not in current:
                status = "host absent from target"
            print(f"  {host} /persist{path}  {status}")
    if not found:
        print("  No matching owner. Other owner names and guest storage are outside this query.")


def feature_data(name, *, graph=False):
    return evaluate(".", f"({FEATURE}) {json.dumps(name or None)} {json.dumps(graph)}")


def inspect(name, retire, base):
    prior = revision(base) if base else None
    try:
        result = feature_data(name)
        previous = {}
        if prior == ".":
            previous = result["claims"]
        elif prior:
            previous = evaluate(prior, f"f: builtins.mapAttrs (_: h: h.claims) (({HOSTS}) f.nixosConfigurations)")
    except subprocess.CalledProcessError:
        if retire:
            print("Evaluation failed. Tracked references only, storage status unknown:")
            references(name, set())
        raise
    rows = result["rows"]
    if not rows and not retire:
        raise ValueError(f"Unknown feature: {name}")
    registered = {file for row in rows for file in row["sources"]["registration"]}
    label = "retirement report (read only)" if retire else "impact"
    print(f"{label} {name}")
    print("Effective selections (including disabled scopes)")
    for row in sorted(rows, key=scope):
        print(f"  {scope(row)}  {'on' if row['enabled'] else 'off'}")
        for source in row["sources"]["selection"]:
            print(f"    selection  {source}")
        for source in row["effective"]:
            print(f"    effective  {source}")
    if not rows:
        print("  No current registration in the evaluated scopes.")
    print("Registration sources (conditional modules included)")
    for path in sorted(registered):
        print(f"  {path}")
    checks = result["checks"]
    print("Check name matches (candidates)")
    matches = [key for key in checks if re.search(rf"(^|-){re.escape(name)}(-|$)", key)]
    print("  " + (", ".join(matches) or "none"))
    if prior:
        print(f"Previous claims from {base}")
    claims_for(name, result["claims"], previous)
    print("Other tracked references (text matches, including comments and tests)")
    sources = references(name, registered)
    print("Checks declared in registration or matching files (candidates)")
    for key in checks:
        for path in result["checkOwners"].get(key, result["checkSources"].get(key, [])):
            if path in sources:
                print(f"  {key}  {path}")
    if retire:
        active = [scope(row) for row in rows if row["enabled"]]
        explicit = [scope(row) for row in rows if row["sources"]["selection"]]
        print("Retirement review")
        print("  Enabled in: " + (", ".join(active) or "none"))
        print("  Explicit selections to review: " + (", ".join(explicit) or "none"))
        print("Use 'just persist report' on the target after activation to inspect actual storage.")
        print("No files, generations or persistent data were removed.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    for command in ["impact", "retire"]:
        sub = commands.add_parser(command)
        sub.add_argument("feature")
        if command == "retire":
            sub.add_argument("base", nargs="?")
    commands.add_parser("graph").add_argument("feature", nargs="?")
    diff = commands.add_parser("diff-config")
    diff.add_argument("base", nargs="?", default="HEAD")
    diff.add_argument("target", nargs="?", default="WORKTREE")
    args = parser.parse_args()
    if hasattr(args, "feature") and (args.command != "graph" or args.feature):
        if not re.fullmatch(r"[a-zA-Z_][a-zA-Z0-9_'-]*", args.feature):
            parser.error("expected a feature name")
    if args.command == "graph":
        from feature_graph import render

        result = feature_data(args.feature, graph=True)
        rows = result["rows"]
        if args.feature and not rows:
            parser.error(f"Unknown feature: {args.feature}")
        print(render(ROOT, args.feature, rows, result["claims"], result["checkSources"], result["checkOwners"]))
    elif args.command == "diff-config":
        diff_config(args.base, args.target)
    else:
        inspect(args.feature, args.command == "retire", getattr(args, "base", None))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Inspection failed: {error}")
