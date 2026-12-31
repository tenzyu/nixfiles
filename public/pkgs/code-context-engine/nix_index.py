"""Adapt static Nix facts to CCE's chunks and graph."""

import hashlib
import json
import sqlite3

from context_engine.models import Chunk, ChunkType, EdgeType, GraphEdge, GraphNode
from context_engine.nix_syntax import Facts, Inventory, analyze


def chunk_nix(source: str, path: str, parser) -> tuple[list[Chunk], Facts]:
    data = source.encode()
    facts = analyze(data, parser=parser)
    chunks = []

    def append(start, stop, line, metadata):
        content = data[start:stop].decode()
        chunks.append(Chunk(
            id=hashlib.sha256(f"nix:{path}:{start}".encode()).hexdigest()[:16],
            content=content, chunk_type=ChunkType.MODULE, file_path=path,
            start_line=line, end_line=line + content.rstrip().count("\n"),
            language="nix", metadata=metadata,
        ))

    bindings = facts.bindings
    if not bindings or bindings[0].line > 1:
        append(0, bindings[0].start if bindings else len(data), 1, {})
    for i, binding in enumerate(bindings):
        start = binding.start if chunks else 0
        stop = bindings[i + 1].start if i + 1 < len(bindings) else len(data)
        append(start, stop, binding.line, {"binding": binding.name, "start": binding.start})
    return chunks, facts


def link_nix(file_node: GraphNode, chunks: list[Chunk], facts: Facts) -> list[GraphEdge]:
    file_node.properties["nix_imports"] = [
        (item.literal, item.kind) for item in facts.inputs if item.kind in ("import", "module")
    ]
    ids = {chunk.metadata["start"]: chunk.id for chunk in chunks if "start" in chunk.metadata}
    ids[None] = file_node.id
    return [
        GraphEdge(source_id=ids[owner], target_id=ids[target], edge_type=EdgeType.REFERENCES)
        for owner, target, _ in facts.uses if target in ids
    ]


def resolve_imports(cursor: sqlite3.Cursor) -> None:
    files = {}
    imports = {}
    for path, node_id, properties in cursor.execute(
        "SELECT file_path, id, properties FROM nodes WHERE node_type = 'file'"
    ):
        files[path] = node_id
        if path.endswith(".nix"):
            imports[path] = json.loads(properties).get("nix_imports", [])
    if not imports:
        return
    cursor.execute("""
        DELETE FROM edges WHERE edge_type = 'imports' AND source_id IN (
            SELECT id FROM nodes WHERE node_type = 'file' AND file_path GLOB '*.nix'
        )
    """)
    if not any(imports.values()):
        return
    inventory = Inventory(files)
    cursor.executemany(
        "INSERT OR IGNORE INTO edges (source_id, target_id, edge_type) VALUES (?, ?, 'imports')",
        (
            (files[source], files[target])
            for source, inputs in imports.items()
            for literal, kind in inputs
            for target, _ in inventory.resolve(source, literal, kind)
        ),
    )
