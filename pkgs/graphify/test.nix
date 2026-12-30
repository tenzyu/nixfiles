{pkgs, ...}: {
  nativeBuildInputs = [pkgs.python3 pkgs.gitMinimal];
  script = ''
    export HOME="$TMPDIR"
    python3 ${./test.py} "$root/bin/graphify"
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
    test -s "$XDG_CACHE_HOME/graphify/$key/graph.json"
    "$root/bin/graphify-search" isolated_symbol | grep -F isolated_symbol
    test "$(git status --porcelain --untracked-files=all)" = "A  example.py"
  '';
}
