{pkgs, ...}: {
  nativeBuildInputs = [pkgs.python3 pkgs.gitMinimal];
  script = ''
    export HOME="$TMPDIR"
    python3 ${./test.py} "$root/bin/graphify"
    python3 ${./test-imports.py} "$root/bin/graphify"
    git init -q isolated
    cd isolated
    export XDG_CACHE_HOME="$TMPDIR/cache"
    echo 'def isolated_symbol(): return 42' > example.py
    git add example.py
    "$root/bin/graphify-index" &
    worker=$!
    "$root/bin/graphify-index"
    wait "$worker"
    key=$(printf %s "$PWD" | sha256sum | cut -d' ' -f1)
    graph="$XDG_CACHE_HOME/graphify/$key/graph.json"
    test -s "$graph"
    search="$root/bin/graphify-search"
    export GRAPHIFY_QUERY_LOG="$TMPDIR/queries.jsonl"
    touch -t 200001010000 "$graph"
    "$search" isolated_symbol | grep -F isolated_symbol
    "$search" isolated_symbol --budget 1600 >/dev/null
    test "$(stat -c %Y "$graph")" = 946684800
    alternate="$TMPDIR/alternate.json"
    cp "$graph" "$alternate"
    echo 'query_budget=400' > "$TMPDIR/.graphifyrc"
    "$search" isolated_symbol --graph "$alternate" >/dev/null
    "$search" isolated_symbol --graph="$alternate" --budget=1200 >/dev/null
    "$root/bin/graphify" query isolated_symbol --graph "$graph" >/dev/null
    python3 - "$graph" "$alternate" <<'PY'
    import json
    import os
    from pathlib import Path
    import sys

    graph, alternate = sys.argv[1:]
    rows = map(json.loads, Path(os.environ["GRAPHIFY_QUERY_LOG"]).read_text().splitlines())
    queries = [(row["corpus"], row["token_budget"]) for row in rows]
    assert queries == [(graph, 800), (graph, 1600), (alternate, 400), (alternate, 1200), (graph, 2000)], queries
    PY
    "$search" --help | grep -F 'Usage: graphify query'
    status=0
    "$search" zzzzqqqq_missing > "$TMPDIR/search.out" 2> "$TMPDIR/search.err" || status=$?
    test "$status" = 4
    grep -Fx 'No matching nodes found.' "$TMPDIR/search.out"
    test ! -s "$TMPDIR/search.err"
    status=0
    "$search" isolated_symbol --budget=bad > "$TMPDIR/search.out" 2> "$TMPDIR/search.err" || status=$?
    test "$status" = 1
    grep -Fx 'error: --budget must be an integer' "$TMPDIR/search.err"
    if grep -F Traceback "$TMPDIR/search.err"; then exit 1; fi
    test "$(git status --porcelain --untracked-files=all)" = "A  example.py"
    printf 'from example import isolated_symbol\ndef fresh_caller(): return isolated_symbol()\n' > caller.py
    git add caller.py
    "$search" isolated_symbol > ../fresh 2> ../refresh.err
    grep -F 'fresh_caller() --calls' ../fresh
    test ! -s ../refresh.err
    rm caller.py
    echo 'def renamed_orchid(): return 42' > example.py
    status=0
    "$search" isolated_symbol > ../removed || status=$?
    test "$status" = 4
    "$search" renamed_orchid | grep -F renamed_orchid
    cp example.py other.py
    git add other.py
    status=0
    "$search" renamed_orchid > ../ambiguous || status=$?
    test "$status" = 3
    grep -F 'path::symbol' ../ambiguous
    "$search" other.py::renamed_orchid | grep -F 'src=other.py'
    rm other.py
    "$search" renamed_orchid | grep -F 'src=example.py'
  '';
}
