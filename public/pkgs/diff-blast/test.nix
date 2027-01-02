{
  pkgs,
  package,
  ...
}: {
  nativeBuildInputs = [pkgs.gitMinimal];
  script = ''
    export HOME="$TMPDIR" XDG_CACHE_HOME="$TMPDIR/cache"
    git init -q repo
    cd repo
    git config user.name Fixture
    git config user.email test@example.invalid
    echo '{ oldSymbol = 1; }' > lib.nix
    echo 'import ./lib.nix' > caller.nix
    echo 'import ./caller.nix' > test-lib.nix
    git add lib.nix caller.nix test-lib.nix
    git commit -qm 'test: seed'
    printf '{\n  newSymbol = 2;\n}\n' > lib.nix
    index=${package.graph}/bin/graphify-index
    "$root/bin/diff-blast" > ../cold
    grep -Fx 'Graphify cold' ../cold
    grep -Fx cold ../cold
    test ! -e "$XDG_CACHE_HOME/graphify"
    test ! -e "$XDG_CACHE_HOME/cce-search"
    "$index"
    key=$(printf %s "$PWD" | sha256sum | cut -d' ' -f1)
    graph="$XDG_CACHE_HOME/graphify/$key"
    cce="$XDG_CACHE_HOME/cce-search/$key"
    touch -t 200001010000 "$graph/graph.json"
    "$root/bin/diff-blast" > ../working
    test "$(stat -c %Y "$graph/graph.json")" = 946684800
    grep -Fx 'Unstaged: lib.nix' ../working
    grep -Fx 'Symbols: newSymbol, oldSymbol' ../working
    grep -F 'Caller +1: caller.nix' ../working
    grep -F 'Caller +2: test-lib.nix' ../working
    grep -F 'Tests: test-lib.nix' ../working
    grep -Fx cold ../working
    test ! -e "$cce/fingerprint"
    git add lib.nix
    echo '{ worktree_only = 3; }' > lib.nix
    "$root/bin/diff-blast" --staged > ../split
    grep -Fx 'Staged: lib.nix' ../split
    grep -F 'Symbols: newSymbol' ../split
    grep -Fx cold ../split
    grep -Fx 'Graphify stale' ../split
    if grep -F 'Caller +' ../split; then exit 1; fi
    "$index"
    ${package.cce}/bin/cce-search --index-only
    "$root/bin/diff-blast" --staged > ../split
    grep -F 'worktree_only = 3' ../split
    if grep -F 'Search ·' ../split; then exit 1; fi
    "$root/bin/diff-blast" --staged --depth 1 --budget 240 > ../staged
    grep -Fx 'Current checkout hints:' ../staged
    grep -Fx 'CCE (current checkout):' ../staged
    grep -F 'Caller +1:' ../staged
    if grep -F 'Caller +2:' ../staged; then exit 1; fi
    test "$(wc -c < ../staged)" -le 240
    git commit -qm 'feat: rename'
    "$root/bin/diff-blast" HEAD~1..HEAD > ../dirty
    grep -Fx 'HEAD~1..HEAD: lib.nix' ../dirty
    grep -F 'Symbols: newSymbol' ../dirty
    grep -F 'CCE (current checkout):' ../dirty
    grep -F 'worktree_only = 3' ../dirty
    git restore lib.nix
    "$root/bin/diff-blast" HEAD~1..HEAD > ../clean
    grep -Fx stale ../clean
    if grep -F worktree_only ../clean; then exit 1; fi
    ${package.cce}/bin/cce-search --index-only
    "$root/bin/diff-blast" HEAD~1..HEAD > ../clean
    grep -Fx 'HEAD~1..HEAD: lib.nix' ../clean
    grep -F 'newSymbol = 2' ../clean
    if grep -F worktree_only ../clean; then exit 1; fi
    base=$(git rev-parse HEAD~1)
    for revision in "$base" "$base..$(git rev-parse HEAD)" "..HEAD" "HEAD~1...HEAD" "BASE..HEAD"; do
      status=0
      "$root/bin/diff-blast" "$revision" > ../output 2> ../error || status=$?
      test "$status" -eq 2
      test ! -s ../output
      grep -F 'diff-blast HEAD~1..HEAD' ../error
      grep -F 'literal HEAD' ../error
      grep -F 'git diff BASE TARGET' ../error
    done
    test -z "$(git status --porcelain)"
    git mv lib.nix 日本語.nix
    "$root/bin/diff-blast" --staged --budget 38 > ../utf8
    test "$(wc -c < ../utf8)" -le 38
    grep -F '日本' ../utf8
    ${pkgs.python3}/bin/python3 -c 'import sys; sys.stdin.buffer.read().decode("utf-8")' < ../utf8
    git restore --staged --worktree .
    printf '{\n  largeChange = 4;\n}\n' > lib.nix
    mkdir 日本語
    touch 日本語/file-{001..230}.txt
    git add lib.nix 日本語
    "$index"
    (
      ${pkgs.util-linux}/bin/flock -x 8
      timeout 10 "$root/bin/diff-blast" --staged > ../busy
    ) 8<"$graph/lock"
    grep -Fx 'Graphify busy' ../busy
    if grep -F 'Caller +' ../busy; then exit 1; fi
    (
      ${pkgs.util-linux}/bin/flock -x 9
      timeout 45 "$root/bin/diff-blast" --staged --budget 640 > ../large
    ) 9<"$cce/lock"
    grep -F '231 paths' ../large
    grep -F 'omitted)' ../large
    grep -F 'Symbols: newSymbol, largeChange' ../large
    grep -F 'Caller +1: caller.nix' ../large
    grep -F 'Tests: test-lib.nix' ../large
    grep -Fx busy ../large
    test "$(wc -c < ../large)" -le 640
    ${pkgs.python3}/bin/python3 -c 'import sys; sys.stdin.buffer.read().decode("utf-8")' < ../large

    git restore --staged --worktree .
    printf 'def adjust():\n    return 1\n' > service.py
    echo 'import service' > a_import.py
    printf 'from service import adjust\ndef use(): return adjust()\n' > z_call.py
    git add service.py a_import.py z_call.py
    git commit -qm 'test: seed callers'
    printf 'Inspect section %s\n' {1..30} > guide.md
    printf 'option%s = true;\n' {1..25} >> guide.md
    printf 'def adjust():\n    return 2\n' > service.py
    echo 'def added(): pass' > new.py
    git add guide.md service.py new.py
    XDG_CACHE_HOME="$TMPDIR/mixed-cache" "$root/bin/diff-blast" --staged > ../mixed
    grep -F 'Symbols: added, adjust, option1, option2' ../mixed
    grep -Fx 'Graphify cold' ../mixed
    grep -Fx cold ../mixed
    test ! -e "$TMPDIR/mixed-cache/graphify"
    test ! -e "$TMPDIR/mixed-cache/cce-search"

    printf 'def extra%s(): pass\n' {1..20} >> new.py
    git add new.py
    "$index"
    "$root/bin/diff-blast" --staged > ../mixed
    if grep -E '^Symbols: .*adjust' ../mixed; then exit 1; fi
    grep '^Caller +1:' ../mixed > ../callers
    head -1 ../callers | grep -Fx 'Caller +1: z_call.py'
    grep -Fx 'Caller +1: a_import.py' ../callers
  '';
}
