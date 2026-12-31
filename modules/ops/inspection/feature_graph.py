"""Join evaluated feature ownership with files and literal Nix inputs."""

import json
import os
from pathlib import Path
import subprocess
import tempfile


def scope(row):
    return "/".join(filter(None, [row["configuration"], row["scope"], row["user"]]))


def paths(root, mode):
    names = subprocess.check_output(["git", "ls-files", "-z", mode], cwd=root)
    return (os.fsdecode(path) for path in names.split(b"\0") if path)


def inputs(root, tracked, seeds):
    from graphify.nix_syntax import Inventory, analyze

    inventory = Inventory(tracked)
    pending = set(seeds)
    visited = set()
    while pending:
        source = pending.pop()
        path = root / source
        if source in visited or path.suffix != ".nix" or not path.is_file() or path.resolve() != path:
            continue
        visited.add(source)
        for item in analyze(path.read_bytes()).inputs:
            for target, relation in inventory.resolve(source, item.literal, item.kind):
                kind = "file" if target in tracked else "directory"
                yield source, relation, kind, target, item.kind in ("module", "glob")
                if kind == "file" and target.endswith(".nix"):
                    pending.add(target)


def render(root, name, rows, inventory, check_sources, check_owners):
    nodes, links = {}, {}

    def link(source, relation, target, inferred=False):
        key = (source, relation, target)
        if not inferred or key not in links:
            links[key] = "INFERRED" if inferred else "EXTRACTED"

    def node(kind, label):
        key = f"{kind}:{label}"
        nodes[key] = dict(id=key, label=label, file_type="code",
                          source_file=label if kind == "file" else "",
                          community=["scope", "feature", "file", "claim", "directory", "local", "check"].index(kind),
                          community_name=kind)
        return key

    for row in rows:
        feature = node("feature", row["feature"])
        if row["enabled"] or row["sources"]["selection"]:
            owner = node("scope", scope(row))
            link(owner, "enables" if row["enabled"] else "disables", feature)
        for path in row["sources"]["registration"]:
            link(node("file", path), "registers", feature)
        for path in row["sources"]["selection"]:
            link(node("file", path), "selects", feature)
        for path in row["effective"]:
            link(node("file", path), "defines", feature)
    for host, claims in inventory.items():
        for claim in claims:
            if not name or claim["owner"] == name:
                path = node("claim", host + ":/persist" + claim["path"])
                link(node("feature", claim["owner"]), "preserves", path)

    registered = {path for row in rows for path in row["sources"]["registration"]}
    tracked = set(paths(root, "--cached"))
    evaluated = registered | {path for row in rows for path in row["effective"]}
    seeds = evaluated.copy()
    if name:
        for path in registered:
            owner = Path(path)
            if owner.name == "default.nix":
                seeds.update(f for f in tracked if f.startswith(str(owner.parent) + "/"))
            else:
                seeds.update(f for f in tracked if f.startswith(path.removesuffix(".nix") + "."))
        for path in sorted(seeds - evaluated):
            link(node("file", path), "colocated", node("feature", name), inferred=True)

    for check, sources in check_sources.items():
        owners = check_owners.get(check, [])
        if name and seeds.isdisjoint(sources + owners):
            continue
        for source in sources:
            link(node("file", source), "declares", node("check", check))
        for owner in owners:
            link(node("file", owner), "owns", node("check", check))

    folders = set()
    for source, relation, kind, target, inferred in inputs(root, tracked, seeds if name else tracked):
        link(node("file", source), relation, node(kind, target), inferred)
        if kind == "directory":
            folders.add(target)

    def include(kind, path):
        child = node(kind, path)
        for parent in Path(path).parents:
            directory = node("directory", str(parent))
            link(directory, "contains", child)
            if name and str(parent) in folders:
                break
            child = directory

    for path in sorted(tracked):
        if not name or any(str(parent) in folders for parent in Path(path).parents):
            include("file", path)
    if not name:
        for path in paths(root, "--others"):
            include("local", path)

    output = Path(tempfile.mkdtemp(prefix="nixfiles-graph-")) / "graph.json"
    output.write_text(json.dumps(dict(
        directed=True, multigraph=True, graph={"schema_version": 1},
        nodes=list(nodes.values()),
        links=[dict(source=a, relation=r, target=b, confidence=confidence)
               for (a, r, b), confidence in sorted(links.items())],
    )))
    return output
