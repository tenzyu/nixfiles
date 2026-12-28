"""Adapt static Nix facts to Graphify's per-file cache and project graph."""

import os
from itertools import chain
from pathlib import Path

from graphify.extractors.base import _make_id, _read_source_bytes
from graphify.ids import _file_stem, decl_salt
from graphify.nix_syntax import Inventory, analyze


def _edge(source, target, relation, line, *, inferred=False):
    return dict(source=source["id"], target=target, relation=relation,
                confidence="INFERRED" if inferred else "EXTRACTED",
                source_file=source["source_file"], source_location=f"L{line}", weight=1.0)


def extract_nix(path: Path) -> dict:
    facts = analyze(_read_source_bytes(path))
    file_id = _make_id(str(path))
    nodes = [dict(id=file_id, label=path.name, file_type="code",
                  source_file=str(path), source_location="L1")]
    edges = []
    index = {None: 0}
    uses = {(owner, target) for owner, target, _ in facts.uses}
    for binding in facts.bindings:
        key = _make_id(file_id, binding.name, str(binding.start))
        index[binding.start] = len(nodes)
        nodes.append(dict(id=key, label=binding.name, file_type="code",
                          source_file=str(path), source_location=f"L{binding.line}"))
        # A simple graph keeps one edge per pair. Keep a direct let use
        # distinct from the definition by anchoring that definition at the file.
        owner = None if (binding.owner, binding.start) in uses else binding.owner
        edges.append(_edge(nodes[index[owner]], key, "defines", binding.line))

    for owner, target, line in facts.uses:
        if target in index:
            edges.append(_edge(nodes[index[owner]], nodes[index[target]]["id"], "uses", line))

    # Node IDs are remapped and disambiguated after cache lookup.
    inputs = [(index[item.owner], item.line, item.literal, item.kind) for item in facts.inputs]
    return {"nodes": nodes, "edges": edges, "nix_inputs": inputs}


def with_nix_sources(changed, scanned):
    """Unchanged importers still need resolution when targets appear or disappear."""
    sources = (p for p in map(Path, scanned) if p.suffix.lower() == ".nix")
    return list(dict.fromkeys(chain(changed, sources)))


def resolve_nix(paths, per_file, root, scan_files, nodes, edges, context):
    from graphify.build import _is_file_node_label

    if not any(result.get("nix_inputs") for result in per_file):
        return
    admitted = paths if scan_files is None else chain.from_iterable(scan_files.values())
    inventory = Inventory(os.path.relpath(p, root) for p in admitted)
    files = {}
    ids = set()
    for node in chain(context or (), nodes):
        ids.add(node["id"])
        source = node.get("_absolute_source") or node.get("source_file")
        if _is_file_node_label(node.get("label"), source):
            key = os.path.relpath(source, root) if os.path.isabs(source) else source
            files[key] = node["id"]

    for path, result in zip(paths, per_file):
        if not result.get("nix_inputs"):
            continue
        source = os.path.relpath(path, root)
        for owner, line, literal, kind in result["nix_inputs"]:
            for target, relation in inventory.resolve(source, literal, kind):
                if target not in files:
                    key = _make_id(_file_stem(Path(target)) if target in inventory.files else target)
                    if not key or key in ids:
                        key = _make_id("nix_asset", target, decl_salt(target))
                    ids.add(key)
                    files[target] = key
                    nodes.append(dict(id=key, label=Path(target).name or target, file_type="code",
                                      source_file=target, _nix_asset=True))
                edges.append(_edge(result["nodes"][owner], files[target], relation, line,
                                   inferred=kind in ("module", "glob")))
