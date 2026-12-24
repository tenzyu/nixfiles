#!/usr/bin/env bash
set -euo pipefail
launch=$1
game=$2
sandbox=$(mktemp -d)
trap 'rm -rf -- "$sandbox"' EXIT

printf '#!%s\nexec "$@"\n' "$(command -v bash)" > "$sandbox/gamemoderun"
{
  printf '#!%s\n' "$(command -v bash)"
  cat <<'STUB'
printf '%s\n' "$@" > "$TEST_LOG"
printf '%s\n' "$$" > "$TEST_PID"
if [[ ${GAME_MODE:-} == slow ]]; then exec sleep 20; fi
exit "${GAME_EXIT:-0}"
STUB
} > "$sandbox/gamescope"
chmod +x "$sandbox/gamemoderun" "$sandbox/gamescope"
export PATH="$sandbox:$PATH"
export TEST_LOG="$sandbox/args" TEST_PID="$sandbox/pid"

rc=0
bash "$game" || rc=$?
[[ $rc == 64 ]]
GAMESCOPE_GAME_WIDTH=800 GAMESCOPE_SCALER=fit bash "$game" player 'file with spaces'
diff -u <(printf '%s\n' --backend sdl -f -W 1366 -H 768 -w 800 -h 576 -F fit -r 60 -- player 'file with spaces') "$TEST_LOG"

bash -euo pipefail "$launch" 'argument with spaces'
diff -u <(printf '%s\n' --backend sdl --steam -f -W 1366 -H 768 -r 60 -- steam 'argument with spaces') "$TEST_LOG"

GAMESCOPE_BACKEND=wayland GAMESCOPE_WIDTH=1920 GAMESCOPE_HEIGHT=1080 GAMESCOPE_REFRESH=120 \
  bash -euo pipefail "$launch" --test
diff -u <(printf '%s\n' --backend wayland --steam -f -W 1920 -H 1080 -r 120 -- steam --test) "$TEST_LOG"

rc=0
GAME_EXIT=17 bash -euo pipefail "$launch" || rc=$?
[[ $rc == 17 ]]

rm "$TEST_PID"
GAME_MODE=slow bash -euo pipefail "$launch" &
launcher=$!
for _ in {1..100}; do
  [[ -s "$TEST_PID" ]] && break
  sleep 0.05
done
# exec preserves the PID; no launcher owns a child process or cleanup trap.
[[ -s "$TEST_PID" && $(cat "$TEST_PID") == "$launcher" ]] || { kill -TERM "$launcher" || true; exit 1; }
kill -TERM "$launcher"
rc=0
wait "$launcher" || rc=$?
[[ $rc == 143 ]]
echo 'Steam launcher: arguments, failure and signal propagation PASS'
