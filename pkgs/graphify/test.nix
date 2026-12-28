{pkgs, ...}: {
  nativeBuildInputs = [pkgs.jq];
  script = ''
    export HOME="$TMPDIR"
    mkdir project
    echo 'def render_example(): return 42' > project/example.py
    mkdir project/lib
    echo '{ imports = [ ./lib ]; services.solarEngine.enable = true; src = ./example.py; }' > project/main.nix
    echo '{ title = "日本"; }' > project/lib/default.nix
    "$root/bin/graphify" update project
    cd project
    "$root/bin/graphify" query render_example | grep -F render_example
    "$root/bin/graphify" query solarEngine | grep -F solarEngine
    jq -e '
      . as $graph |
      any(.links[]; .relation == "imports_from" and
        (.target as $id | any($graph.nodes[]; .id == $id and (.source_file | endswith("lib/default.nix"))))) and
      any(.links[]; .relation == "references" and
        (.target as $id | any($graph.nodes[]; .id == $id and (.source_file | endswith("example.py")))))
    ' graphify-out/graph.json
    test -s graphify-out/graph.html
    if grep -q '<script src="https:' graphify-out/graph.html; then exit 1; fi
  '';
}
