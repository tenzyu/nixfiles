"""Read-only queries against evaluated flake outputs and tracked source files."""

import argparse
import json
from pathlib import Path
import re
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[2]
HOSTS = (ROOT / "lib/operator/inspect-hosts.nix").read_text()
FEATURE = (ROOT / "lib/operator/inspect-feature.nix").read_text()


def run(*args):
    return subprocess.check_output(args, cwd=ROOT, text=True).strip()


def revision(ref):
    if ref == "WORKTREE":
        return "."
    sha = run("git", "rev-parse", "--verify", "--end-of-options", ref + "^{commit}")
    return f"git+{ROOT.as_uri()}?rev={sha}&allRefs=1"


def evaluate(ref, output, projection):
    return json.loads(run(
        "nix", "eval", "--json", "--no-update-lock-file",
        "--option", "allow-import-from-derivation", "false",
        f"{ref}#{output}", "--apply", projection,
    ))


def features(ref):
    return evaluate(ref, "featureInventory.features",
                    "map (row: { inherit (row) configuration scope user feature enabled; })")


def hosts(ref, *, builds=False):
    projection = HOSTS
    if not builds:
        projection = f"hosts: builtins.mapAttrs (_: h: {{ inherit (h) claims; }}) (({HOSTS}) hosts)"
    return evaluate(ref, "nixosConfigurations", projection)


def scope(row):
    return "/".join(filter(None, [row["configuration"], row["scope"], row["user"]]))


def snapshot(ref):
    data = {}
    for name, host in hosts(ref, builds=True).items():
        data[f"system/{name}"] = host["system"]
        for user, drv in host["homes"].items():
            data[f"home/{name}/{user}"] = drv
        for item in host["claims"]:
            data[f"persist/{name}{item['path']}"] = item["owner"]
    for row in features(ref):
        data[f"feature/{scope(row)}/{row['feature']}"] = "on" if row["enabled"] else "off"
    return data


def diff_config(base, target):
    left, right = revision(base), revision(target)
    before, after = snapshot(left), snapshot(right)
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
    # Include the full Nix identifier alphabet so jay never matches jay-tools.
    token = r"[a-zA-Z0-9_'-]"
    match = re.compile(rf"(?<!{token}){re.escape(name)}(?!{token})")
    option = re.compile(r"\b(?:local\.)?features\.([a-zA-Z0-9_'-]+)\.enable\b")
    candidates = set()
    files = run("git", "ls-files", "-z", "--", "*.nix", "*.sh", "*.py", "*.yml",
                "*.yaml", "*.md", "justfile", "*/justfile")
    for path in sorted(filter(None, files.split("\0"))):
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
            print(f"  {path}:{','.join(hits)}")
    if candidates - {name}:
        print("Other feature flags in registration files (possible dependencies)")
        print("  " + ", ".join(sorted(candidates - {name})))


def claims_for(name, current, previous):
    print("Preservation declarations (matching owner, no disk inspection)")
    found = False
    for host in sorted(current.keys() | previous.keys()):
        now = current.get(host, {}).get("claims", [])
        old = previous.get(host, {}).get("claims", [])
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


def inspect(name, retire, base):
    prior = revision(base) if base else None
    try:
        rows = evaluate(".", "featureInventory", f"({FEATURE}) {json.dumps(name)}")
    except subprocess.CalledProcessError:
        if retire:
            print("Evaluation failed. Tracked references only, storage status unknown:")
            references(name, set())
        raise
    if not rows and not retire:
        raise ValueError(f"Unknown feature: {name}")
    inventory = hosts(".")
    previous = hosts(prior) if prior else {}
    registered = {file for row in rows for file in row["sources"]["registration"]}
    print(f"{name} — {'retirement report (read only)' if retire else 'impact'}")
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
    checks = evaluate(".", "checks.x86_64-linux", "builtins.attrNames")
    print("Check name matches (candidates)")
    matches = [key for key in checks if re.search(rf"(^|-){re.escape(name)}(-|$)", key)]
    print("  " + (", ".join(matches) or "none"))
    if prior:
        print(f"Previous claims from {base}")
    claims_for(name, inventory, previous)
    print("Other tracked references (text matches, including comments and tests)")
    references(name, registered)
    if retire:
        active = [scope(row) for row in rows if row["enabled"]]
        explicit = [scope(row) for row in rows if row["sources"]["selection"]]
        print("Retirement review")
        print("  Enabled in: " + (", ".join(active) or "none"))
        print("  Explicit selections to review: " + (", ".join(explicit) or "none"))
        print("Use 'just persist' on the target after activation to inspect actual storage.")
        print("No files, generations or persistent data were removed.")


def graph(name):
    projection = f"({FEATURE}) {json.dumps(name)}" if name else "i: i.features"
    rows = evaluate(".", "featureInventory", projection)
    if not rows:
        raise ValueError(f"Unknown feature: {name}")
    nodes, links = {}, set()

    def node(kind, label):
        key = f"{kind}:{label}"
        nodes[key] = dict(id=key, label=label, file_type="code",
                          source_file=label if kind == "file" else "",
                          community=["scope", "feature", "file", "claim"].index(kind),
                          community_name=kind)
        return key

    for row in rows:
        if not (name or row["enabled"] or row["sources"]["selection"]):
            continue
        feature = node("feature", row["feature"])
        owner = node("scope", scope(row))
        links.add((owner, "enables" if row["enabled"] else "disables", feature))
        for path in row["sources"]["registration"]:
            links.add((node("file", path), "registers", feature))
        for path in row["sources"]["selection"]:
            links.add((node("file", path), "selects", feature))
        for path in row.get("effective", []):
            links.add((node("file", path), "defines", feature))
    for host, state in hosts(".").items():
        for claim in state["claims"]:
            if not name or claim["owner"] == name:
                path = node("claim", host + ":/persist" + claim["path"])
                links.add((node("feature", claim["owner"]), "preserves", path))

    output = Path(tempfile.mkdtemp(prefix="nixfiles-graph-")) / "graph.json"
    output.write_text(json.dumps(dict(
        directed=True, multigraph=True, graph={"schema_version": 1},
        nodes=list(nodes.values()),
        links=[dict(source=a, relation=r, target=b, confidence="EXTRACTED")
               for a, r, b in sorted(links)],
    )))
    print(output)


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
        graph(args.feature)
    elif args.command == "diff-config":
        diff_config(args.base, args.target)
    else:
        inspect(args.feature, args.command == "retire", getattr(args, "base", None))


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Inspection failed: {error}")
