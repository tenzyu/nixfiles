"""Exercise function-local Python imports through the installed update command."""

import json
from pathlib import Path
import subprocess
import sys


project = Path("python-project")
src = project / "src"
archive = project / "old/src"
for directory in (src, archive):
    directory.mkdir(parents=True)
    (directory / "v3_gate.py").write_text("def allow(): pass\n")
    (directory / "lexicon.py").write_text("def lookup(): pass\n")
    (directory / "actions.py").write_text(
        "\n" * 67 + "def run():\n    import v3_gate as gate\n"
        "def sibling():\n    gate.allow()\n"
    )
(src / "providers.py").write_text(
    "\n" * 268 + "def load():\n    if enabled:\n        import lexicon\n"
)
(src / "brain.py").write_text("def same(): pass\n")
(src / "reaction.py").write_text("\n\nfrom brain import same\n")
(src / "conditional.py").write_text("if enabled:\n    import lexicon\n")
(src / "nested.py").write_text(
    "class Service:\n    def load(self):\n        def inner():\n"
    "            if TYPE_CHECKING:\n                from brain import same\n"
)
(src / "missing.py").write_text(
    "def load():\n    import archived_only, ambiguous\n"
    "    # import brain\n    return 'import lexicon'\n"
)
(archive / "archived_only.py").write_text("def unused(): pass\n")
for directory in (src / "one", archive):
    directory.mkdir(exist_ok=True)
    (directory / "ambiguous.py").write_text("def unused(): pass\n")


def update():
    subprocess.run([sys.argv[1], "update", "."], cwd=project, check=True)
    graph = json.loads((project / "graphify-out/graph.json").read_text())
    nodes = {node["id"]: node for node in graph["nodes"]}
    imports = []
    for edge in graph["links"]:
        source, target = nodes[edge["source"]], nodes[edge["target"]]
        assert not (source["label"] == "sibling()" and target["label"] == "allow()"), edge
        if edge["relation"] not in ("imports", "imports_from"):
            continue
        if not target["label"].endswith(".py"):
            continue
        assert source["label"].endswith(".py"), edge
        assert source["source_file"] == edge["source_file"], edge
        assert edge["confidence"] == "EXTRACTED", edge
        imports.append((source["source_file"], target["source_file"], edge["relation"],
                        edge["source_location"], edge.get("type_only", False)))
    return sorted(imports)


expected = [
    ("src/actions.py", "src/v3_gate.py", "imports", "L69", False),
    ("old/src/actions.py", "old/src/v3_gate.py", "imports", "L69", False),
    ("src/providers.py", "src/lexicon.py", "imports", "L271", False),
    ("src/conditional.py", "src/lexicon.py", "imports", "L2", False),
    ("src/reaction.py", "src/brain.py", "imports_from", "L3", False),
    ("src/nested.py", "src/brain.py", "imports_from", "L5", True),
]
assert (actual := update()) == sorted(expected), actual
assert update() == sorted(expected)

# A cached importer must follow edits and target deletion without binding to old/src.
gate = src / "v3_gate.py"
gate.unlink()
assert (actual := update()) == sorted(row for row in expected if row[1] != "src/v3_gate.py"), actual
gate.write_text("def allow(): return True\n")
assert (actual := update()) == sorted(expected), actual
(src / "actions.py").write_text("def run(): pass\n")
assert (actual := update()) == sorted(row for row in expected if row[0] != "src/actions.py"), actual
