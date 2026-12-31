"""Exercise Graphify's installed CLI with unchanged Nix importers."""

import json
from pathlib import Path
import subprocess
import sys


graphify = sys.argv[1]
project = Path("project")
output = project / "graphify-out"
(project / "lib").mkdir(parents=True)
(project / "assets").mkdir()
(project / "example.py").write_text("def render_example(): return 42\n")
(project / "assets/run.sh").write_text("echo demo\n")
(project / "assets/data.txt").write_text("example\n")
(project / "assets/hidden.nix").write_text("{ privateName = true; }")
(project / "assets/visible.nix").write_text("{ visible = true; }")
(project / ".graphifyignore").write_text("assets/hidden*\n")
(project / "public/lib/a-b.nix").write_text('{ title = "日本"; }')
(project / "public/lib/a_b.nix").write_text("{ port = 80; }")
default = project / "public/lib/default.nix"
default.write_text("{ port = 8123; }")
(project / "main.nix").write_text("""\
{ lib, ... }:
let settings = import ./lib;
in {
  services = { solarEngine.enable = true; };
  left = settings.port;
  right = settings.port;
  shadow = settings: settings.port;
  inner = let settings = 3; in settings;
  bare = import public/lib/a-b.nix;
  paren = builtins.import (./lib/a_b.nix);
  imports = lib.optional true ./later.nix;
  data = { modules = [ ./assets/data.txt ]; };
  src = ./example.py;
  script = ./assets/run.sh;
  pattern = "${./assets}/*.nix";
  ignored = ./assets/hidden.nix;
}
""")


def update():
    subprocess.run([graphify, "update", project], check=True)
    raw = (output / "graph.json").read_text()
    assert "hidden.nix" not in raw and "privateName" not in raw
    graph = json.loads(raw)
    nodes = {node["id"]: node for node in graph["nodes"]}
    edges = set()
    for edge in graph["links"]:
        source, target = nodes[edge["source"]], nodes[edge["target"]]
        if edge["source_file"] != "project/main.nix" or edge["relation"] == "defines":
            continue
        end = target["source_file"]
        if edge["relation"] == "uses":
            end = (target["label"], target["source_location"])
        edges.add((source["label"], edge["relation"], end, edge["confidence"], edge["source_location"]))
    return edges, sorted((key, n["source_file"], n["label"]) for key, n in nodes.items())


initial = update()
expected = {
    ("settings", "imports_from", "project/lib/default.nix", "EXTRACTED", "L2"),
    ("left", "uses", ("settings", "L2"), "EXTRACTED", "L5"),
    ("right", "uses", ("settings", "L2"), "EXTRACTED", "L6"),
    ("inner", "uses", ("settings", "L8"), "EXTRACTED", "L8"),
    ("bare", "imports_from", "project/lib/a-b.nix", "EXTRACTED", "L9"),
    ("paren", "imports_from", "project/lib/a_b.nix", "EXTRACTED", "L10"),
    ("data.modules", "references", "project/assets/data.txt", "EXTRACTED", "L12"),
    ("src", "references", "project/example.py", "EXTRACTED", "L13"),
    ("script", "references", "project/assets/run.sh", "EXTRACTED", "L14"),
    ("pattern", "references", "project/assets", "EXTRACTED", "L15"),
    ("pattern", "matches", "project/assets/visible.nix", "INFERRED", "L15"),
}
assert initial[0] == expected, initial[0] ^ expected
for name in ("render_example", "services.solarEngine.enable"):
    query = subprocess.check_output([graphify, "query", name], cwd=project, text=True)
    assert name in query, query
    if name.startswith("services."):
        assert "src=project/main.nix loc=L4" in query, query
html = (output / "graph.html").read_text()
assert html and '<script src="https:' not in html

default.rename("backup")
removed, nodes = update()
assert removed == {row for row in expected if row[0] != "settings"}, removed
assert all(path != "project/lib/default.nix" for _, path, _ in nodes)
Path("backup").rename(default)
assert update() == initial

(project / "later.nix").write_text("{ extra = true; }")
added = update()
assert added[0] == expected | {("imports", "imports_from", "project/later.nix", "INFERRED", "L11")}
output.rename("prior")
assert update() == added

(project / ".gitignore").write_text("assets/run.sh\nassets/data.txt\nlater.nix\n")
ignored, nodes = update()
assert ignored == {row for row in expected if row[0] not in ("script", "data.modules")}, ignored
assert all(not path.endswith(("run.sh", "data.txt", "later.nix")) for _, path, _ in nodes)
(project / ".gitignore").unlink()
assert update() == added

(project / "main.nix").write_text("""\
{ lib, ... }:
let cfg.one = 1; cfg.two = 2;
in {
  chosen = cfg.one;
  imports = lib.optionals true [ ./later.nix ];
  data = { imports = [ ./later.nix ]; };
}
""")
edges, _ = update()
assert edges == {
    ("chosen", "uses", ("cfg.one", "L2"), "EXTRACTED", "L4"),
    ("imports", "imports_from", "project/later.nix", "INFERRED", "L5"),
    ("data.imports", "references", "project/later.nix", "EXTRACTED", "L6"),
}, edges
