{...}: {
  script = ''
    export HOME="$TMPDIR"
    mkdir project
    echo 'def render_example(): return 42' > project/example.py
    "$root/bin/graphify" update project
    cd project
    "$root/bin/graphify" query render_example | grep -F render_example
    test -s graphify-out/graph.html
    if grep -q '<script src="https:' graphify-out/graph.html; then exit 1; fi
  '';
}
