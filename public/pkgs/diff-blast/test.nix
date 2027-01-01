{pkgs, ...}: {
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
    "$root/bin/diff-blast" > ../working
    grep -Fx 'Unstaged: lib.nix' ../working
    grep -F 'Symbols: newSymbol' ../working
    grep -F 'Caller +1: caller.nix' ../working
    grep -F 'Caller +2: test-lib.nix' ../working
    grep -F 'Tests: test-lib.nix' ../working
    grep -F 'lib.nix:' ../working
    git add lib.nix
    echo '{ worktree_only = 3; }' > lib.nix
    "$root/bin/diff-blast" --staged > ../split
    grep -Fx 'Staged: lib.nix' ../split
    grep -F 'Symbols: newSymbol' ../split
    grep -F 'worktree_only = 3' ../split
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
  '';
}
