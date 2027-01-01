set -euo pipefail
export TERM=dumb
script=$(realpath "$1")
lifecycle_fixture=$(realpath "$2")
justfile=$(realpath "$3")
kernel_recipes=$(realpath "$4")
cli=$(realpath "$5")
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
cd "$scratch"
mkdir bin blocked
for tool in ssh nix nix-store iets sudo nh; do
  ln -s "$(type -P false)" "blocked/$tool"
done
export XDG_CACHE_HOME="$scratch/cache"
export FIXTURE="$scratch" PATH="$scratch/bin:$scratch/blocked:$PATH"
export DRV=/nix/store/11111111111111111111111111111111-system.drv
export OUT=/nix/store/22222222222222222222222222222222-system
export OPERATOR_DIR=$(dirname "$script") REAL_GREP=$(type -P grep)
stub() {
  printf '#!%s\n%s\n' "$(type -P bash)" "$2" > "$scratch/bin/$1"
  chmod +x "$scratch/bin/$1"
}
export JAY=/nix/store/33333333333333333333333333333333-jay-1.15.1
export K=/nix/store/55555555555555555555555555555555-linux-zen-7.3.8
export ASSET=/nix/store/44444444444444444444444444444444-asset
mkdir -p modules/ops
cp -R --no-preserve=mode "$OPERATOR_DIR" modules/ops/system
script=$PWD/modules/ops/system/remote-realise.sh
mkdir "$FIXTURE/profiles"
sed -i "s|/nix/var/nix/profiles|$FIXTURE/profiles|" modules/ops/system/store-policy.sh
stub grep '
[[ $* == "-vE ^[[:space:]]*(#|$) /etc/nix/machines" ]] || exit 60
echo "ssh-ng://nixbuilder@neko7 x86_64-linux /root/.ssh/neko7-nixbuilder 4 1 big-parallel - -"
if [[ ${MULTIPLE:-0} == 1 ]]; then echo "second-machine"; fi
'
stub nix '
case "$1 $2" in
  "derivation show")
    if [[ $3 == "$ASSET.drv" ]]; then
      printf "{\"derivations\":{\"%s.drv\":{\"outputs\":{\"out\":{\"method\":\"flat\",\"hash\":\"sha256-AAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAAA=\"}},\"name\":\"asset\",\"env\":{\"out\":\"%s\"},\"structuredAttrs\":{\"urls\":[\"https://github.com/org/repo/releases/download/v1/asset\"]}}}}\n" "${ASSET##*/}" "$ASSET"
      exit 0
    fi
    echo plan >> "$FIXTURE/events"
    [[ $* == *"--store daemon --no-update-lock-file --no-write-lock-file"* ]] || exit 61
    if [[ ${EXPECT_IMPURE:-} == nix ]]; then
      [[ $* == *"--no-write-lock-file --impure $TARGET" ]] || exit 61
    else
      [[ " $* " != *" --impure "* ]] || exit 61
    fi
    if [[ -n ${KERNEL:-} ]]; then
      printf "{\"derivations\":{\"%s\":{\"inputs\":{\"drvs\":{\"%s.drv\":{}}},\"outputs\":{\"out\":{\"path\":\"%s\"}}}}}\\n" "${DRV##*/}" "${K##*/}" "${OUT##*/}"
    elif [[ ${NO_OUTPUT:-0} == 1 ]]; then
      printf "{\"derivations\":{\"%s\":{\"outputs\":{}}}}\n" "${DRV##*/}"
    else
      printf "{\"derivations\":{\"%s\":{\"outputs\":{\"out\":{\"path\":\"%s\"}}}}}\n" "${DRV##*/}" "${OUT##*/}"
    fi ;;
  "store prefetch-file")
    echo fetch >> "$FIXTURE/events"
    [[ $* == *"--name asset --expected-hash sha256-"* ]] || exit 82
    printf "{\"storePath\":\"%s\"}\n" "${FETCHED:-$ASSET}" ;;
  "build --store")
    echo root >> "$FIXTURE/events"
    [[ $* == *"--store daemon --offline --out-link"* && $* == *"$OUT"* && -f "$FIXTURE/valid" ]] || exit 62
    ln -sfn "$OUT" "${@: -2:1}" ;;
  *) exit 63 ;;
esac'
stub iets '
echo instantiate >> "$FIXTURE/events"
format=bar
if [[ -n ${NIXFILES_UI_FD:-} ]]; then format=internal-json; fi
impure=
if [[ ${EXPECT_IMPURE:-} == iets ]]; then impure="--impure "; fi
[[ $* == "eval-jobs --flake --max-memory-size 0 --eval-store daemon --log-format $format ${impure}.#"* ]] || exit 64
if [[ ${JOB_ERROR:-0} == 1 ]]; then echo "{\"error\":\"fixture failure\"}"; exit 0; fi
printf "{\"attr\":\"\",\"drvPath\":\"%s\"}\n" "$DRV"
if [[ ${EXTRA_JOB:-0} == 1 ]]; then echo "{}"; fi'
stub nix-store '
if [[ $3 == --realise ]]; then
  [[ $* == "--store daemon --realise $OUT --add-root $PWD/result --indirect" ]] || exit 70
  ln -sfn "$OUT" "$6"
  exit
fi
if [[ $1 == -qR ]]; then
  if [[ ${DENIED:-0} == 1 ]]; then echo "$ASSET.drv"; fi
  exit 0
fi
if [[ $1 == -q && $2 == --outputs && $3 == "$ASSET.drv" ]]; then echo "$ASSET"; exit 0; fi
if [[ $1 == --check-validity ]]; then exit 1; fi
[[ $1 == --store && $2 == daemon && $3 == --check-validity ]] || exit 66
case "$4" in
  "$DRV") [[ ${MISSING_DRV:-0} == 0 ]] ;;
  "$OUT") [[ -f "$FIXTURE/valid" ]] ;;
  *) exit 67 ;;
esac'
stub readlink '
if [[ $1 == -e && $2 == /run/current-system && ${CURRENT_SAME:-0} == 1 ]]; then
  echo "$OUT"
  exit 0
fi
if [[ $1 == -e && $2 == */result && -L $2 ]]; then
  exec '"$(type -P readlink)"' "$2"
fi
exec '"$(type -P readlink)"' "$@"'
stub ssh 'exit 77'
stub sudo '
if [[ $* == "-n -v" ]]; then
  echo auth-check >> "$FIXTURE/events"
  [[ ${AUTH_REQUIRED:-0} == 0 && ! -e "$FIXTURE/expired" ]]
  exit $?
fi
if [[ $* == -v ]]; then
  echo auth-prompt >> "$FIXTURE/events"
  rm -f "$FIXTURE/expired"
  if [[ ${TTY_PROMPT:-0} == 1 ]]; then
    printf "remote authentication: " >&2
    read -r response </dev/tty
    [[ $response == fixture-response ]] || exit 74
    printf "authentication accepted\n" >&2
  fi
  [[ ${AUTH_FAIL:-0} == 0 ]]
  exit $?
fi
[[ $1 == -n ]] || exit 68
[[ ! -e "$FIXTURE/expired" ]] || exit 77
shift
if [[ $1 == -- && $2 == */ssh && ${*: -2:1} == nixfiles-retain-neko5-v1 ]]; then
  [[ ${*: -1} == "$OUT" && $* == *"-i /root/.ssh/neko7-nixbuilder -- nixbuilder@neko7 "* ]] || exit 75
  echo retain >> "$FIXTURE/events"
  exit "${RETAIN_STATUS:-0}"
fi
if [[ $1 == -- && $2 == */ssh && ${*: -1} == nixfiles-build-telemetry-v1 ]]; then
  [[ $* == *"-oStrictHostKeyChecking=yes"* && $* == *"-oIdentitiesOnly=yes"* &&
     $* == *"-i /root/.ssh/neko7-nixbuilder -- nixbuilder@neko7 nixfiles-build-telemetry-v1" ]] || exit 75
  if [[ ${TELEMETRY_FAIL:-0} == 1 ]]; then exit 76; fi
  printf "%s\n" \
    "{\"version\":1,\"interface\":\"ens18\",\"monotonic_ns\":1000000000,\"rx_bytes\":0,\"tx_bytes\":0,\"cpu_busy\":0,\"cpu_total\":0}" \
    "{\"version\":1,\"interface\":\"ens18\",\"monotonic_ns\":2000000000,\"rx_bytes\":62500000,\"tx_bytes\":1000000,\"cpu_busy\":40,\"cpu_total\":100}"
  exec sleep 60
fi
[[ $1 == -- && $2 == env &&
   $3 == "NIX_SSHOPTS=-oBatchMode=yes -oStrictHostKeyChecking=yes -oIdentitiesOnly=yes" &&
   $4 == /run/current-system/sw/bin/nix ]] || exit 68
shift 4
format=bar-with-logs
if [[ -n ${NIXFILES_UI_FD:-} ]]; then format=internal-json; fi
peer="ssh-ng://nixbuilder@neko7?ssh-key=/root/.ssh/neko7-nixbuilder&compress=true&max-connections=4"
case "$1" in
  copy)
    if [[ $* == "copy --to $peer $ASSET" ]]; then
      echo seed >> "$FIXTURE/events"
      touch "$FIXTURE/seeded"
    else exit 84; fi ;;
  build)
    if [[ ${5:-} == local ]]; then
      echo import >> "$FIXTURE/events"
      [[ $# == 18 && $2 == --log-format && $3 == "$format" && $4 == --store &&
         $6 == --max-jobs && $7 == 0 && $8 == --option &&
         $9 == builders && -z ${10} && ${11} == --option &&
         ${12} == narinfo-cache-negative-ttl && ${13} == 0 &&
         ${14} == --option && ${15} == extra-substituters &&
         ${16} == "$peer&priority=1000&trusted=true" &&
         ${17} == --no-link && ${18} == "$OUT" ]] || exit 71
      if [[ $format == internal-json ]]; then
        printf "%s\n" \
          "@nix {\"action\":\"start\",\"id\":3,\"level\":3,\"parent\":0,\"text\":\"copying paths\",\"type\":103}" \
          "@nix {\"action\":\"start\",\"id\":4,\"level\":3,\"parent\":3,\"text\":\"copying system\",\"type\":100,\"fields\":[\"/nix/store/22222222222222222222222222222222-system\",\"ssh-ng://neko7\",\"local://\"]}" \
          "@nix {\"action\":\"result\",\"id\":3,\"type\":105,\"fields\":[1,2,1,0]}" >&2
        sleep 1.3
        printf "%s\n" "@nix {\"action\":\"stop\",\"id\":4}" "@nix {\"action\":\"stop\",\"id\":3}" >&2
      fi
      [[ ${FAIL_COPY:-0} == 0 ]] || exit 72
      touch "$FIXTURE/valid"
      exit 0
    fi
    if [[ ${10:-} == "$K.drv^out,modules" && $5 == "$peer" ]]; then
      echo kernel >> "$FIXTURE/events"
      if [[ ${EXPIRE_AFTER_KERNEL:-0} == 1 ]]; then touch "$FIXTURE/expired"; fi
      echo "$K"
      exit 0
    fi
    echo remote >> "$FIXTURE/events"
    [[ $# == 10 && $2 == --log-format && $3 == "$format" && $4 == --store && $5 == "$peer" &&
       $6 == --eval-store && $7 == daemon &&
       $8 == --no-link && $9 == --print-out-paths && ${10} == "$DRV^out" ]] || exit 69
    if [[ $format == internal-json ]]; then
      printf "%s\n" \
        "@nix {\"action\":\"start\",\"id\":1,\"level\":3,\"parent\":0,\"text\":\"\",\"type\":104}" \
        "@nix {\"action\":\"start\",\"id\":2,\"level\":3,\"parent\":1,\"text\":\"building ffmpeg\",\"type\":105,\"fields\":[\"/nix/store/11111111111111111111111111111111-ffmpeg.drv\",\"neko7\",1,1]}" \
        "@nix {\"action\":\"result\",\"id\":1,\"type\":105,\"fields\":[3,4,1,0]}" \
        "@nix {\"action\":\"start\",\"level\":4,\"id\":51,\"parent\":1,\"type\":101,\"text\":\"downloading https://cache.example/nar/fixture\",\"fields\":[\"https://cache.example/nar/fixture\"]}" \
        "@nix {\"action\":\"result\",\"id\":51,\"type\":105,\"fields\":[31250000,31250000,0,0]}" >&2
      sleep 1.3
      printf "%s\n" "@nix {\"action\":\"stop\",\"id\":51}" "@nix {\"action\":\"stop\",\"id\":2}" "@nix {\"action\":\"stop\",\"id\":1}" >&2
    fi
    if [[ ${DENIED:-0} == 1 && ! -e $FIXTURE/seeded ]]; then
      printf "@nix {\"action\":\"start\",\"type\":105,\"id\":5,\"fields\":[\"%s.drv\"]}\n" "$ASSET" >&2
      echo "@nix {\"action\":\"result\",\"id\":5,\"fields\":[\"curl: (22) The requested URL returned error: 403\"]}" >&2
      exit 70
    fi
    [[ ${FAIL_REMOTE:-0} == 0 ]] || exit 70
    printf "%s\n" "${WRONG_OUT:-$OUT}" ;;
  *) exit 73 ;;
esac'
reset() { rm -f events valid result seeded; }
expect() {
  local -a steps
  read -ra steps <<< "$1"
  printf '%s\n' "${steps[@]}" > expected
  cmp expected events
}
remote() { bash "$script" "$@" > out; }
fail() { if remote "$@"; then echo 'unexpected success' >&2; exit 1; fi; }
run_case() {
  local steps=$1
  shift
  reset
  "$@"
  expect "$steps"
}
cold='plan auth-check remote auth-check import root'

touch result
bash "$script" --plan .#fixture | jq -e --arg drv "$DRV" --arg out "$OUT" '.drv == $drv and .out == $out' >/dev/null
expect plan
[[ -f result && ! -L result ]]
run_case "$cold" remote .#fixture
test "$(cat out)" = "$OUT"
[[ $(readlink result) == "$OUT" ]]
rm events
remote .#fixture
expect 'plan root'
JOB_ERROR=1 run_case instantiate fail --iets .#fixture 2> diagnostic
"$REAL_GREP" -F "fixture failure" diagnostic
EXTRA_JOB=1 run_case instantiate fail --iets .#fixture 2> diagnostic
"$REAL_GREP" -F "Expected one flake job, got 2" diagnostic
run_case "instantiate $cold" remote --iets .#fixture
run_case "$cold" remote "$DRV"
KERNEL=missing run_case 'plan auth-check kernel auth-check remote auth-check import root' remote .#fixture
EXPIRE_AFTER_KERNEL=1 KERNEL=missing run_case 'plan auth-check kernel auth-check auth-prompt remote auth-check import root' remote .#fixture
DENIED=1 run_case "plan auth-check remote fetch auth-check seed auth-check remote auth-check import root" remote .#fixture
DENIED=1 FETCHED=$JAY run_case 'plan auth-check remote fetch' fail .#fixture
WRONG_OUT=/nix/store/wrong run_case 'plan auth-check remote' fail .#fixture
FAIL_REMOTE=1 run_case 'plan auth-check remote' fail .#fixture
FAIL_COPY=1 run_case 'plan auth-check remote auth-check import' fail .#fixture
authenticated='plan auth-check auth-prompt remote auth-check auth-prompt import root'
AUTH_REQUIRED=1 run_case "$authenticated" remote .#fixture
AUTH_REQUIRED=1 AUTH_FAIL=1 run_case 'plan auth-check auth-prompt' fail .#fixture
MISSING_DRV=1 run_case plan fail .#fixture
NO_OUTPUT=1 run_case plan fail .#fixture
reset
MULTIPLE=1 fail .#fixture
test ! -e events
touch result
fail .#fixture
test ! -e events
reset
export OUT=$lifecycle_fixture
export TARGET=.#nixosConfigurations.neko5.config.system.build.toplevel
stub hostname 'echo neko5'
stub grep '
case "$*" in
  "-qvE ^[[:space:]]*(#|$) /etc/nix/machines") exit 0 ;;
  "-vE ^[[:space:]]*(#|$) /etc/nix/machines") echo "ssh-ng://nixbuilder@neko7 x86_64-linux /root/.ssh/neko7-nixbuilder 4 1 big-parallel - -" ;;
  *) exit 60 ;;
esac'
stub nh '
exec {contender}<"$FIXTURE/profiles"
if flock -n "$contender"; then echo "Activation escaped host lock" >&2; exit 68; fi
echo nh >> "$FIXTURE/events"
if [[ ${CURRENT_SAME:-0} == 1 ]]; then
  [[ $* == "os switch $OUT --no-rom --offline --diff never" ]] || exit 99
else
  [[ $* == "os switch $OUT --no-rom --offline" ]] || exit 99
  echo "PATHS: 1 -> 2 (+1, -0)"
fi
printf "> Building NixOS configuration\n"
printf "> Activating configuration\n"
echo "Starting [systemd-run] $OUT/bin/switch-to-configuration test..."
echo "restarting the following user units: nixos-activation.service"
printf "> Adding configuration to bootloader\n"
'
FAIL_COPY=1 run_case 'plan auth-check remote auth-check import' fail "$TARGET"
RETAIN_STATUS=1 run_case "$cold retain" remote "$TARGET" 2> warning
"$REAL_GREP" -F "could not retain" warning
test "$(cat out)" = "$OUT"
reset
cp "$justfile" justfile
mkdir -p modules/ops/kernel
cp "$kernel_recipes" modules/ops/kernel/justfile
cp -R --no-preserve=mode "$cli" modules/ops/cli
EXPECT_IMPURE=iets just plan --impure > plan-log
expect 'instantiate plan'
rm events
EXPECT_IMPURE=nix just plan nix --impure > plan-log
expect plan
rm events
capture_ui() { TERM=xterm script -qec "stty rows 30 cols 100; just $2" /dev/null > "$1"; }
authenticate_ui() {
  printf 'fixture-response\nfixture-response\n' | AUTH_REQUIRED=1 TTY_PROMPT=1 capture_ui "$@"
}
save_evidence() {
  if [[ -n ${OPERATOR_EVIDENCE:-} ]]; then cp "$1" "$OPERATOR_EVIDENCE/$2.ansi"; fi
}
require_text() {
  local log=$1 needle
  shift
  for needle; do
    "$REAL_GREP" -F -- "$needle" "$log" >/dev/null || { echo "Missing output in $log: $needle" >&2; return 1; }
  done
}
reject_text() {
  local log=$1 needle
  shift
  for needle; do
    if "$REAL_GREP" -F -- "$needle" "$log" >/dev/null; then
      echo "Unexpected output in $log: $needle" >&2
      return 1
    fi
  done
}
authenticate_ui ui-log switch
save_evidence ui-log cold
expect "instantiate $authenticated retain nh"
require_text ui-log 'Building on neko7' 'RX 500 Mbps' 'CPU 40%' 'RX 59.6 MiB observed over 1.0s' \
  'Nix HTTP(obs)' 'Nix HTTP (remote phase) | 29.8 MiB observed' 'Importing system closure' \
  'ffmpeg' 'Switch complete' 'nixos-activation.service'
reject_text ui-log 'is not in the store' 'Starting [systemd-run]'
python3 - ui-log <<'CHECK'
import pathlib, sys
log = pathlib.Path(sys.argv[1]).read_text()
assert log.count("remote authentication: ") == 2, log
for suffix in log.split("remote authentication: ")[1:]:
    assert "\x1b[" not in suffix.split("authentication accepted", 1)[0], suffix
CHECK
rm events
export XDG_STATE_HOME="$scratch/profile-state"
TERM=dumb EXPECT_IMPURE=iets just switch --profile -- --impure > profile-log 2>&1
expect 'instantiate plan root nh'
python3 - <<'CHECK'
import json, os, pathlib
path, = pathlib.Path(os.environ["XDG_STATE_HOME"]).glob("nixfiles/operator/profile-*/profile.json")
r = json.loads(path.read_text())
assert r["complete"], r
assert [(p["name"], p["status"]) for p in r["phases"]] == [
    ("evaluation", "done"), ("remote", "skipped"), ("import", "skipped"),
    ("root", "done"), ("activation", "done")], r
assert [s["name"] for s in r["steps"]] == [
    "instantiate (iets)", "inspect derivation", "local-root"], r
CHECK
rm events
capture_ui ui-hit 'build > ui-out'
save_evidence ui-hit hit
expect 'instantiate plan root'
test "$(cat ui-out)" = "$OUT"
require_text ui-hit 'System closure already available' 'Build complete'
reject_text ui-hit 'Importing system closure'
rm events
EXPECT_IMPURE=iets just switch -- --impure > switch-log 2>&1
expect 'instantiate plan root nh'
rm events
CURRENT_SAME=1 capture_ui ui-switch-hit switch
expect 'instantiate plan root nh'
save_evidence ui-switch-hit switch-hit
require_text ui-switch-hit 'No package changes (same system closure)'
reject_text ui-switch-hit 'PATHS:'
reset
status=0
FAIL_REMOTE=1 capture_ui ui-fail switch || status=$?
save_evidence ui-fail fail
test "$status" = 70 || test "$status" = 1
# just maps recipe failures to its own status; the view retains the native code.
expect 'instantiate plan auth-check remote'
require_text ui-fail 'Switch failed (exit 70,'
python3 "$OPERATOR_DIR/test-progress.py" --screen ui-switch-hit ui-log ui-fail
reset
authenticate_ui ui-profile 'switch --profile'
expect "instantiate $authenticated retain nh"
python3 - <<'CHECK'
import json, os, pathlib
reports = [json.loads(p.read_text()) for p in pathlib.Path(os.environ["XDG_STATE_HOME"]).glob("nixfiles/operator/profile-*/profile.json")]
r, = [r for r in reports if r["phases"][1]["status"] == "done"]
assert r["complete"], r
assert all(p["status"] == "done" for p in r["phases"]), r
assert r["elapsed_ms"] == r["unattributed_ms"] + sum(p["elapsed_ms"] for p in r["phases"]), r
assert r["remote_observation"]["nix_http_observed_bytes"] == 31250000, r
assert r["remote_observation"]["host_first_sample"] is not None, r
rows = r["projection_observations"]
assert [row["phase"] for row in rows] == ["remote", "import"], rows
assert all(row["state"] == "finished" and row["pending_bytes"] == 0 for row in rows), rows
CHECK
require_text ui-profile 'Switch profile:'
TELEMETRY_FAIL=1 run_case "instantiate $cold retain nh" capture_ui ui-telemetry-fail switch
require_text ui-telemetry-fail 'telemetry unavailable' 'Nix HTTP (remote phase) | 29.8 MiB observed' 'Switch complete'
run_case "instantiate $cold retain nh" python3 "$OPERATOR_DIR/test-progress.py" --exercise resize
run_case 'instantiate plan auth-check remote' python3 "$OPERATOR_DIR/test-progress.py" --exercise interrupt
exec {held}<"$FIXTURE/profiles"
flock -n "$held"
run_case "$cold" remote .#fixture
reset
if bash modules/ops/system/os.sh switch > out; then exit 1; fi
test ! -L result
run_case plan remote --plan .#fixture
exec {held}<&-
run_case "$cold" remote .#fixture
echo 'Remote realisation boundary tests passed.'
