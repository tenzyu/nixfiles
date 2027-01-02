set -euo pipefail
script=$(realpath "$1")
lifecycle_fixture=$(realpath "$2")
justfile=$(realpath "$3")
kernel_recipes=$(realpath "$4")
cli=$(realpath "$5")
source "$(dirname "$script")/_test-stubs.sh"
init_fixture "$(dirname "$script")" ssh nix nix-store iets sudo nh
script=$PWD/modules/ops/system/remote-realise.sh
export XDG_CACHE_HOME="$FIXTURE/cache"
export DRV=/nix/store/11111111111111111111111111111111-system.drv
export OUT=/nix/store/22222222222222222222222222222222-system
export JAY=/nix/store/33333333333333333333333333333333-jay-1.15.1
export K=/nix/store/55555555555555555555555555555555-linux-zen-7.3.8
export ASSET=/nix/store/44444444444444444444444444444444-asset

stub_grep remote
stub_nix remote
stub_iets remote
stub_nix_store remote
stub_sudo remote
stub ssh 'exit 77'
stub readlink '[[ $1 == -e && $2 == /run/current-system && ${CURRENT_SAME:-0} == 1 ]] && { echo "$OUT"; exit 0; }
[[ $1 == -e && $2 == */result && -L $2 ]] && exec "$REAL_READLINK" "$2"
exec "$REAL_READLINK" "$@"'

remote() { bash "$script" "$@" > out; }
fail() { fail_cmd remote "$@"; }
run_case() { local steps=$1; shift; reset_fixture "$FIXTURE/valid" "$FIXTURE/seeded"; "$@"; expect_seq "$steps"; }
cold='plan auth-check remote auth-check import root'
authenticated='plan auth-check auth-prompt remote auth-check auth-prompt import root'

touch result
bash "$script" --plan .#fixture | jq -e --arg drv "$DRV" --arg out "$OUT" '.drv == $drv and .out == $out' >/dev/null
expect plan
[[ -f result && ! -L result ]]
run_case "$cold" remote .#fixture
[[ $(cat out) == "$OUT" && $(readlink result) == "$OUT" ]]
rm "$FIXTURE/events"; remote .#fixture; expect_seq 'plan root'
JOB_ERROR=1 run_case instantiate fail --iets .#fixture 2> diagnostic
require_text diagnostic "fixture failure"
EXTRA_JOB=1 run_case instantiate fail --iets .#fixture 2> diagnostic
require_text diagnostic "Expected one flake job, got 2"
run_case "instantiate $cold" remote --iets .#fixture
run_case "$cold" remote "$DRV"
KERNEL=missing run_case 'plan auth-check kernel auth-check remote auth-check import root' remote .#fixture
EXPIRE_AFTER_KERNEL=1 KERNEL=missing run_case 'plan auth-check kernel auth-check auth-prompt remote auth-check import root' remote .#fixture
DENIED=1 run_case "plan auth-check remote fetch auth-check seed auth-check remote auth-check import root" remote .#fixture
DENIED=1 FETCHED=$JAY run_case 'plan auth-check remote fetch' fail .#fixture
WRONG_OUT=/nix/store/wrong run_case 'plan auth-check remote' fail .#fixture
FAIL_REMOTE=1 run_case 'plan auth-check remote' fail .#fixture
FAIL_COPY=1 run_case 'plan auth-check remote auth-check import' fail .#fixture
AUTH_REQUIRED=1 run_case "$authenticated" remote .#fixture
AUTH_REQUIRED=1 AUTH_FAIL=1 run_case 'plan auth-check auth-prompt' fail .#fixture
MISSING_DRV=1 run_case plan fail .#fixture
NO_OUTPUT=1 run_case plan fail .#fixture
reset_fixture "$FIXTURE/valid" "$FIXTURE/seeded"; MULTIPLE=1 fail .#fixture; test ! -e "$FIXTURE/events"
touch result; fail .#fixture; test ! -e "$FIXTURE/events"

reset_fixture "$FIXTURE/valid" "$FIXTURE/seeded"
export OUT=$lifecycle_fixture TARGET=.#nixosConfigurations.neko5.config.system.build.toplevel
stub hostname 'echo neko5'
stub_grep both
stub_nh remote
FAIL_COPY=1 run_case 'plan auth-check remote auth-check import' fail "$TARGET"
RETAIN_STATUS=1 run_case "$cold retain" remote "$TARGET" 2> warning
require_text warning "could not retain"; [[ $(cat out) == "$OUT" ]]

reset_fixture "$FIXTURE/valid" "$FIXTURE/seeded"
cp "$justfile" justfile
mkdir -p modules/ops/kernel
cp "$kernel_recipes" modules/ops/kernel/justfile
cp -R --no-preserve=mode "$cli" modules/ops/cli
EXPECT_IMPURE=iets just plan --impure > plan-log; expect_seq 'instantiate plan'; rm "$FIXTURE/events"
EXPECT_IMPURE=nix just plan nix --impure > plan-log; expect_seq plan; rm "$FIXTURE/events"
authenticate_ui() { printf 'fixture-response\nfixture-response\n' | AUTH_REQUIRED=1 TTY_PROMPT=1 capture_ui "$1" "just $2"; }

authenticate_ui ui-log switch; save_evidence ui-log cold
expect_seq "instantiate $authenticated retain nh"
require_text ui-log 'Building on neko7' 'RX 500 Mbps' 'CPU 40%' 'RX 59.6 MiB observed over 1.0s' \
  'Nix HTTP(obs)' 'Nix HTTP (remote phase) | 29.8 MiB observed' 'Importing system closure' \
  'ffmpeg' 'Switch complete' 'nixos-activation.service'
reject_text ui-log 'is not in the store' 'Starting [systemd-run]'
python3 -c '
import pathlib, sys
log = pathlib.Path(sys.argv[1]).read_text()
assert log.count("remote authentication: ") == 2, log
for s in log.split("remote authentication: ")[1:]:
    assert "\x1b[" not in s.split("authentication accepted", 1)[0], s
' ui-log

rm "$FIXTURE/events"; export XDG_STATE_HOME="$FIXTURE/profile-state"
TERM=dumb EXPECT_IMPURE=iets just switch --profile -- --impure > profile-log 2>&1
expect_seq 'instantiate plan root nh'
check_profile '
r, = reports
assert r["complete"], r
assert [(p["name"], p["status"]) for p in r["phases"]] == [("evaluation", "done"), ("remote", "skipped"), ("import", "skipped"), ("root", "done"), ("activation", "done")], r
assert [s["name"] for s in r["steps"]] == ["instantiate (iets)", "inspect derivation", "local-root"], r'

rm "$FIXTURE/events"; capture_ui ui-hit 'just build > ui-out'; save_evidence ui-hit hit
expect_seq 'instantiate plan root'; [[ $(cat ui-out) == "$OUT" ]]
require_text ui-hit 'System closure already available' 'Build complete'
reject_text ui-hit 'Importing system closure'

rm "$FIXTURE/events"; EXPECT_IMPURE=iets just switch -- --impure > switch-log 2>&1; expect_seq 'instantiate plan root nh'
rm "$FIXTURE/events"; CURRENT_SAME=1 capture_ui ui-switch-hit 'just switch'; expect_seq 'instantiate plan root nh'
save_evidence ui-switch-hit switch-hit
require_text ui-switch-hit 'No package changes (same system closure)'; reject_text ui-switch-hit 'PATHS:'

reset_fixture "$FIXTURE/valid" "$FIXTURE/seeded"; status=0
FAIL_REMOTE=1 capture_ui ui-fail 'just switch' || status=$?
save_evidence ui-fail fail
[[ $status == 70 || $status == 1 ]]
expect_seq 'instantiate plan auth-check remote'
require_text ui-fail 'Switch failed (exit 70,'
python3 "$OPERATOR_DIR/test-progress.py" --screen ui-switch-hit ui-log ui-fail

reset_fixture "$FIXTURE/valid" "$FIXTURE/seeded"
authenticate_ui ui-profile 'switch --profile'
expect_seq "instantiate $authenticated retain nh"
check_profile '
r, = [r for r in reports if r["phases"][1]["status"] == "done"]
assert r["complete"] and all(p["status"] == "done" for p in r["phases"]), r
assert r["elapsed_ms"] == r["unattributed_ms"] + sum(p["elapsed_ms"] for p in r["phases"]), r
assert r["remote_observation"]["nix_http_observed_bytes"] == 31250000 and r["remote_observation"]["host_first_sample"] is not None, r
rows = r["projection_observations"]
assert [row["phase"] for row in rows] == ["remote", "import"] and all(row["state"] == "finished" and row["pending_bytes"] == 0 for row in rows), rows'
require_text ui-profile 'Switch profile:'

TELEMETRY_FAIL=1 run_case "instantiate $cold retain nh" capture_ui ui-telemetry-fail 'just switch'
require_text ui-telemetry-fail 'telemetry unavailable' 'Nix HTTP (remote phase) | 29.8 MiB observed' 'Switch complete'
run_case "instantiate $cold retain nh" python3 "$OPERATOR_DIR/test-progress.py" --exercise resize
run_case 'instantiate plan auth-check remote' python3 "$OPERATOR_DIR/test-progress.py" --exercise interrupt

exec {held}<"$FIXTURE/profiles"; flock -n "$held"
run_case "$cold" remote .#fixture
reset_fixture "$FIXTURE/valid" "$FIXTURE/seeded"
fail_cmd bash modules/ops/system/os.sh switch; test ! -L result
run_case plan remote --plan .#fixture
exec {held}<&-
run_case "$cold" remote .#fixture
echo 'Remote realisation boundary tests passed.'
