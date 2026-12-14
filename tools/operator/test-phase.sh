# The progress adapter cannot change stdout or a command's exit status.
set -euo pipefail
source "$1"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
phase_interval=1
phase_run "fixture" bash -c 'sleep 2; printf "output\n"' >"$scratch/out" 2>"$scratch/log"
test "$(cat "$scratch/out")" = output
grep -F '==> fixture ...' "$scratch/log"
grep -E '^    fixture: waiting \([0-9]+s elapsed\)$' "$scratch/log"
grep -E '^fixture: [0-9]+s$' "$scratch/log"
cp "$scratch/log" "$scratch/complete"
sleep 2
cmp "$scratch/log" "$scratch/complete"
status=0
phase_run "fixture failure" bash -c 'echo error >&2; exit 42' >"$scratch/out" 2>"$scratch/log" || status=$?
test "$status" = 42
test ! -s "$scratch/out"
grep -F 'error' "$scratch/log"
grep -E '^fixture failure: failed \([0-9]+s, exit 42\)$' "$scratch/log"
phase_interval=0 phase_run "native" bash -c 'sleep 2; echo output' >"$scratch/out" 2>"$scratch/log"
test "$(cat "$scratch/out")" = output
! grep -F waiting "$scratch/log"
grep -E '^native: [0-9]+s$' "$scratch/log"
# Presentation-only labels must neither send protocol events nor require ACKs.
(
  exec {NIXFILES_UI_FD}<>/dev/null
  for label in "resolve (iets)" "renamed resolution" "register derivations (iets)" "inspect derivation"; do
    test "$(phase_run "$label" printf '%s' output)" = output
    status=0
    phase_run "$label" bash -c 'exit 42' || status=$?
    test "$status" = 42
  done
)
echo 'Phase progress and exit-status tests passed'
