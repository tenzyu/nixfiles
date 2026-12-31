{pkgs, ...}: {
  nativeBuildInputs = [pkgs.gitMinimal];
  script = ''
    export HOME="$TMPDIR/home"
    mkdir -p "$HOME/dev" "$HOME/bin"
    export PATH="$HOME/bin:$PATH"
    git config --global core.hooksPath "$root/hooks"
    git config --global user.name Test
    git config --global user.email test@example.invalid
    git init -q "$HOME/repo"
    cd "$HOME/repo"
    if git commit --allow-empty -m bad 2>err; then exit 1; fi
    grep -F 'line 1' err
    grep -F 'feat(cli):' err
    for msg in 'feat(api)!: change it' 'Merge branch x' 'Revert "x"' 'fixup! x' 'squash! x'; do
      git commit -q --allow-empty -m "$msg"
    done
    test ! -e "$HOME/.cache/agent-hooks"
    cat >.git/hooks/commit-msg <<'SH'
    #!${pkgs.runtimeShell}
    echo "$@" > "$HOME/args"
    cat > "$HOME/stdin"
    exit 17
    SH
    chmod +x .git/hooks/commit-msg
    cp .git/hooks/commit-msg .git/hooks/pre-commit
    git worktree add -q --detach "$HOME/wt"
    cd "$HOME/wt"
    echo 'fix: test' > msg
    code=0
    echo preserved | "$root/hooks/commit-msg" msg extra || code=$?
    test "$code" = 17
    grep -Fx 'msg extra' "$HOME/args"
    grep -Fx preserved "$HOME/stdin"
    if git commit -q --allow-empty -m 'test: rejected by pre-commit'; then exit 1; fi
    mkdir custom
    git config core.hooksPath custom
    git commit -q --allow-empty -m local
    git config --unset core.hooksPath
    for name in cce-search graphify-index; do
      cat > "$HOME/bin/$name" <<'SH'
    #!${pkgs.runtimeShell}
    echo "$(basename "$0") $*" >> "$HOME/events"
    SH
      chmod +x "$HOME/bin/$name"
    done
    git init -q "$HOME/dev/repo"
    cd "$HOME/dev/repo"
    wait_for_events() {
      for i in {1..100}; do
        if test -f "$HOME/events" && test "$(wc -l < "$HOME/events")" = "$1"; then
          return 0
        fi
        sleep .05
      done
      return 1
    }
    for event in post-checkout post-merge post-commit; do "$root/hooks/$event"; done
    wait_for_events 2
    grep -Fx 'cce-search --index-only' "$HOME/events"
    grep -E '^graphify-index *$' "$HOME/events"
    cd "$HOME/wt"
    key=$(printf %s "$PWD" | sha256sum | cut -d' ' -f1)
    mkdir -p "$HOME/.cache/graphify/$key"
    "$root/hooks/post-merge" 0
    wait_for_events 4
  '';
}
