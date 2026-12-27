"""Join evaluated feature ownership with files and literal Nix inputs."""

from fnmatch import fnmatchcase
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile


def scope(row):
    return "/".join(filter(None, [row["configuration"], row["scope"], row["user"]]))


def paths(root, mode):
    names = subprocess.check_output(["git", "ls-files", "-z", mode], cwd=root)
    return (os.fsdecode(path) for path in names.split(b"\0") if path)


def inputs(root, tracked, directories, seeds):
    import tree_sitter_nix
    from tree_sitter import Language, Parser, Query, QueryCursor

    language = Language(tree_sitter_nix.language())
    parser = Parser(language)
    query = QueryCursor(Query(language, "(path_expression) @path"))
    pending = set(seeds)
    visited = set()
    while pending:
        source = pending.pop()
        path = root / source
        if source in visited or path.suffix != ".nix" or not path.is_file() or path.resolve() != path:
            continue
        visited.add(source)
        tree = parser.parse(path.read_bytes())
        for expr in query.captures(tree.root_node).get("path", []):
            value = os.fsdecode(expr.text)
            if value.startswith("/") or "${" in value:
                continue
            target = os.path.normpath(os.path.join(os.path.dirname(source), value))
            if target in tracked:
                yield source, "references", "file", target
                if target.endswith(".nix"):
                    pending.add(target)
            elif target in directories:
                yield source, "references", "directory", target
                for relation, child in named_inputs(expr, target, tracked):
                    yield source, relation, "file", child


def named_inputs(expr, directory, tracked):
    suffix = expr.parent.next_sibling
    if expr.parent.type != "interpolation" or not suffix or suffix.type != "string_fragment":
        return
    text = os.fsdecode(suffix.text)
    match = re.match(r"/([\w./+*-]+)(?=$|[\s\"';)])", text)
    if not match or (match.end() == len(text) and suffix.next_named_sibling):
        return
    child = os.path.normpath(os.path.join(directory, match[1]))
    if child in tracked:
        yield "references", child
    elif "*" in child:
        folder, pattern = os.path.split(child)
        for candidate in tracked:
            parent, name = os.path.split(candidate)
            if parent == folder and fnmatchcase(name, pattern):
                yield "matches", candidate


def render(root, name, rows, inventory):
    nodes, links = {}, set()

    def node(kind, label):
        key = f"{kind}:{label}"
        nodes[key] = dict(id=key, label=label, file_type="code",
                          source_file=label if kind == "file" else "",
                          community=["scope", "feature", "file", "claim", "directory", "local"].index(kind),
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
    for host, claims in inventory.items():
        for claim in claims:
            if not name or claim["owner"] == name:
                path = node("claim", host + ":/persist" + claim["path"])
                links.add((node("feature", claim["owner"]), "preserves", path))

    registered = {path for row in rows for path in row["sources"]["registration"]}
    tracked = set(paths(root, "--cached"))
    directories = {str(d) for f in tracked for d in Path(f).parents}
    seeds = set()
    if name:
        for path in registered:
            owner = Path(path)
            if owner.name == "default.nix":
                seeds.update(f for f in tracked if f.startswith(str(owner.parent) + "/"))
            else:
                seeds.update(f for f in tracked if f.startswith(path.removesuffix(".nix") + "."))
        for path in sorted(seeds - registered):
            links.add((node("file", path), "colocated", node("feature", name)))

    folders = set()
    for source, relation, kind, target in inputs(root, tracked, directories, seeds if name else tracked):
        links.add((node("file", source), relation, node(kind, target)))
        if kind == "directory":
            folders.add(target)

    def include(kind, path):
        child = node(kind, path)
        for parent in Path(path).parents:
            directory = node("directory", str(parent))
            links.add((directory, "contains", child))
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
        links=[dict(source=a, relation=r, target=b, confidence="INFERRED" if r in {"colocated", "matches"} else "EXTRACTED")
               for a, r, b in sorted(links)],
    )))
    return output
