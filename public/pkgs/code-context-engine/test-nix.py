"""Exercise binding lookup and incremental graph updates through the installed CCE."""

import json
import re
import sqlite3
import subprocess
import sys
from pathlib import Path

cce = sys.argv[1]
query = "services.system.orbit.engine.enable"


def mcp_search():
    messages = [
        {"id": 1, "method": "initialize", "params": {
            "protocolVersion": "2025-03-26", "capabilities": {},
            "clientInfo": {"name": "package-check", "version": "1"},
        }},
        {"method": "notifications/initialized"},
        {"id": 2, "method": "tools/call", "params": {
            "name": "context_search", "arguments": {"query": query},
        }},
    ]
    with subprocess.Popen([cce, "serve"], stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as proc:
        for message in messages:
            print(json.dumps({"jsonrpc": "2.0", **message}), file=proc.stdin, flush=True)
            if "id" in message:
                response = json.loads(proc.stdout.readline())
                assert "result" in response, response
        proc.stdin.close()
        assert proc.wait(timeout=20) == 0
    return response["result"]["content"][0]["text"]


def index(*args):
    subprocess.run([cce, "index", *args], check=True)


def graph():
    database, = Path.home().rglob("graph.db")
    with sqlite3.connect(database) as db:
        nodes = db.execute("SELECT id, name, file_path FROM nodes ORDER BY id").fetchall()
        edges = db.execute("""
            SELECT e.edge_type, s.name, t.name, s.file_path, t.file_path
            FROM edges e LEFT JOIN nodes s ON s.id=e.source_id
            LEFT JOIN nodes t ON t.id=e.target_id ORDER BY 1,2,3,4,5
        """).fetchall()
    assert all(None not in edge for edge in edges), edges
    return nodes, edges


def check_imports(expected):
    nodes, edges = graph()
    imports = {(src, dst) for kind, _, _, src, dst in edges if kind == "imports"}
    assert imports == {("main.nix", target) for target in expected}, imports
    return nodes, edges


source = Path("main.nix")
source.write_text("""let
  settings = import ./pkg;
in {
  bare = import public/lib/bare.nix;
  wrapped = import (./lib/paren.nix);
  imports = [ ./later.nix ./ignored.nix ./pkg/skipped.nix ];
  meta.modules = [ ./lib/data.nix ]; pair = { a = 1; b = 2; };
  title = "日本語"; left = settings.port; right = settings.port;
  shadow = settings: settings.port;
  services = {
    system = {
      orbit = {
        engine = {
          enable = true;
        };
      };
    };
  };
}
""")
Path("dynamic.nix").write_text('let name = "a"; in rec { x.${name} = 1; selected = x.a; }')
Path("lib").mkdir()
for name in ("bare", "paren", "data"):
    Path(f"lib/{name}.nix").write_text("{ value = 1; }")
Path(".cceignore").write_text("ignored.nix\npkg/skipped.nix\n")
Path("ignored.nix").write_text("{ hidden = true; }")
for n in range(60):
    Path(f"decoy{n}.nix").write_text(f'{{ note = "{query}"; }}\n')

index()
cli = subprocess.check_output([cce, "search", query], text=True)
mcp = mcp_search()
assert re.search(r"^\s*1\. main\.nix:14-\d+\s+enable = true;", cli, re.MULTILINE), cli
assert mcp.startswith("[main.nix:14]") and "enable = true;" in mcp.split("---")[0], mcp
same_line = subprocess.check_output([cce, "search", "pair.b"], text=True)
assert re.search(r"^\s*1\. main\.nix:7-7\s+b = 2;", same_line, re.MULTILINE), same_line
base = {"public/lib/bare.nix", "public/lib/paren.nix"}
initial = check_imports(base)
names = {name for _, name, path in initial[0] if path == "main.nix"}
assert {query, "services.system", "pair.a", "pair.b", "title", "left", "right", "shadow"} <= names, names
uses = {(s, t) for kind, s, t, src, _ in initial[1] if kind == "references" and src == "main.nix"}
assert uses == {("left", "settings"), ("right", "settings")}, uses

package = Path("pkg/default.nix")
package.parent.mkdir()
package.write_text("{ port = 8123; }")
later = Path("later.nix")
later.write_text('{ title = "変更"; }')
targets = base | {str(package), str(later)}
index()
added = check_imports(targets)
index("--full")
assert check_imports(targets) == added
package.write_text("{ port = 9000; }")
index("--path", str(package))
check_imports(targets)
package.unlink()
Path("pkg/skipped.nix").write_text("{ excluded = true; }")
index("--path", "pkg")
check_imports(base | {str(later)})
later.unlink()
index()
assert check_imports(base) == initial
package.write_text("{ port = 8123; }")
later.write_text('{ title = "変更"; }')
index()
assert check_imports(targets) == added
source.write_text("{ title = 1; }")
index("--path", str(source))
nodes, edges = check_imports(set())
assert not any(kind == "references" and src == "main.nix" for kind, _, _, src, _ in edges)
assert query not in {name for _, name, _ in nodes}
