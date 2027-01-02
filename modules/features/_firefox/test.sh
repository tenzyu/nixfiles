set -euo pipefail

cd "$TMPDIR"
firefox=$1
launch() {
    result="$TMPDIR/$1" "$firefox" --private-window 'https://fixture.invalid/a b'
}

legacy="$HOME/.config/mozilla/firefox"
mkdir -p "$legacy/default"
echo sentinel > "$legacy/profiles.ini"
ln -s "$legacy/profiles.ini" "$legacy/default/user.js"
snapshot() {
    find "$legacy" -printf '%p %m %i %T@ %l\n' | sort
    cat "$legacy/profiles.ini"
}
snapshot > before
launch one &
pid=$!
launch two
wait "$pid"
cmp one two
profile=$(cat one)
test "$profile" = "$HOME/.local/state/nixfiles-firefox/browser/default"
echo session > "$profile/session"
launch again
grep -Fx session "$profile/session"
chmod 500 "$profile"
launch locked
test ! -e "$(dirname "$(cat locked)")"
test "$(stat -c %a "$profile")" = 500
grep -Fx session "$profile/session"
chmod 700 "$profile"
launch recovered
cmp one recovered

export XDG_CONFIG_HOME="$TMPDIR/readonly" XDG_STATE_HOME="$TMPDIR/readonly"
mkdir "$XDG_CONFIG_HOME"
chmod 500 "$XDG_CONFIG_HOME" "$HOME"
launch readonly-result
test ! -e "$(cat readonly-result)"
test -z "$(ls -A "$XDG_CONFIG_HOME")"
chmod 700 "$HOME"
export XDG_STATE_HOME="$TMPDIR/conflict"
mkdir -m 700 "$XDG_STATE_HOME"
ln -s "$legacy" "$XDG_STATE_HOME/nixfiles-firefox"
launch conflict-link
test ! -e "$(cat conflict-link)"
test "$(readlink "$XDG_STATE_HOME/nixfiles-firefox")" = "$legacy"
snapshot > after
diff -u before after
