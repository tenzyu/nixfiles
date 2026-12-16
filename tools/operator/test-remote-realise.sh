# Offline boundary test. Never use the real daemon, SSH identity, or sudo.
set -euo pipefail
export TERM=dumb
script=$(realpath "$1")
lifecycle_fixture=$(realpath "$2")
justfile=$(realpath "$3")
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
cd "$scratch"
mkdir bin
export XDG_CACHE_HOME="$scratch/cache"
export FIXTURE="$scratch" PATH="$scratch/bin:$PATH"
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
mkdir -p tools/operator modules/50-features/nix/_internal
cp "$OPERATOR_DIR"/{os.sh,phase.sh,result.sh,remote-realise.sh,recovery.py,progress.py,telemetry.py,switch_profile.py} tools/operator/
script=$PWD/tools/operator/remote-realise.sh
echo '{"tenzyu":{"url":"https://fixture.invalid","key":"fixture:pin"}}' > modules/50-features/nix/_internal/shared-caches.json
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
    if [[ -n ${KERNEL:-} ]]; then
      printf "{\"derivations\":{\"%s\":{\"inputs\":{\"drvs\":{\"%s.drv\":{}}},\"outputs\":{\"out\":{\"path\":\"%s\"}}}}}\\n" "${DRV##*/}" "${K##*/}" "${OUT##*/}"
    elif [[ ${NO_OUTPUT:-0} == 1 ]]; then
      printf "{\"derivations\":{\"%s\":{\"outputs\":{}}}}\n" "${DRV##*/}"
    else
      printf "{\"derivations\":{\"%s\":{\"outputs\":{\"out\":{\"path\":\"%s\"}}}}}\n" "${DRV##*/}" "${OUT##*/}"
    fi ;;
  "store verify")
    echo verify >> "$FIXTURE/events"
    [[ $* == *"--store https://fixture.invalid --sigs-needed 1 --no-contents --option trusted-public-keys fixture:pin "* && ${*: -1} == "$JAY" && $CACHE == hit ]] ;;
  "store prefetch-file")
    echo fetch >> "$FIXTURE/events"
    [[ $* == *"--name asset --expected-hash sha256-"* ]] || exit 82
    printf "{\"storePath\":\"%s\"}\n" "${FETCHED:-$ASSET}" ;;
  "build --store")
    if [[ ${*: -1} == "$JAY" ]]; then
      [[ $* == *"--max-jobs 0 --builders  --no-link"* ]] || exit 83
      echo substitute >> "$FIXTURE/events"
      exit 0
    fi
    echo root >> "$FIXTURE/events"
    [[ $* == *"--store daemon --offline --out-link"* && $* == *"$OUT"* && -f "$FIXTURE/valid" ]] || exit 62
    ln -sfn "$OUT" result ;;
  *) exit 63 ;;
esac'
stub iets '
case "$1 $2" in
  "plumbing resolve")
    echo resolve >> "$FIXTURE/events"
    if [[ -n ${NIXFILES_UI_FD:-} ]]; then
      printf "iets: input \047nixpkgs\047 is not in the store (%s), fetching it\n" "$OUT" >&2
    fi
    printf "{\"roots\":[{\"drv\":\"%s\",\"output\":\"out\"}]}\n" "$DRV" ;;
  "build --builder")
    echo register >> "$FIXTURE/events"
    format=bar
    if [[ -n ${NIXFILES_UI_FD:-} ]]; then format=internal-json; fi
    [[ $* == *"--builder daemon --no-build --log-format $format"* ]] || exit 64 ;;
  *) exit 65 ;;
esac'
stub nix-store '
if [[ $1 == -qR ]]; then
  if [[ -n ${CACHE:-} ]]; then echo "$JAY.drv"; fi
  if [[ ${DENIED:-0} == 1 ]]; then echo "$ASSET.drv"; fi
  exit 0
fi
if [[ $1 == -q && $2 == --outputs && $3 == "$JAY.drv" ]]; then echo "$JAY"; exit 0; fi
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
if [[ $1 == -e && $2 == result && -L result ]]; then
  exec '"$(type -P readlink)"' result
fi
exec '"$(type -P readlink)"' "$@"'
stub ssh 'exit 77'
stub sudo '
if [[ $* == "-n -v" ]]; then
  echo auth-check >> "$FIXTURE/events"
  [[ ${AUTH_REQUIRED:-0} == 0 ]]
  exit $?
fi
if [[ $* == -v ]]; then
  echo auth-prompt >> "$FIXTURE/events"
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
shift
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
  path-info)
    [[ $* == "path-info --store $peer $JAY" && $CACHE == present ]] ;;
  copy)
    if [[ $* == "copy --substitute-on-destination --to $peer $JAY" ]]; then
      echo warm >> "$FIXTURE/events"
    elif [[ $* == "copy --to $peer $ASSET" ]]; then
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
expect() { printf '%s\n' "$@" > expected; cmp expected events; }
fail() { if bash "$script" "$@" > out; then echo 'unexpected success' >&2; exit 1; fi; }
bash "$script" --plan .#fixture | jq -e --arg drv "$DRV" --arg out "$OUT" '.drv == $drv and .out == $out' >/dev/null
expect plan
reset
bash "$script" .#fixture > out
expect plan auth-check remote auth-check import root
test "$(cat out)" = "$OUT"
rm events
bash "$script" .#fixture > out
expect plan root
reset
bash "$script" --iets .#fixture > out
expect resolve register plan auth-check remote auth-check import root
reset
bash "$script" "$DRV" > out
expect plan auth-check remote auth-check import root
reset
KERNEL=missing bash "$script" .#fixture > out
expect plan auth-check kernel remote auth-check import root
reset
CACHE=hit bash "$script" .#fixture > out
expect plan auth-check verify substitute warm remote auth-check import root
reset
JAY=/nix/store/33333333333333333333333333333333-linux-zen-7.3.8 CACHE=hit bash "$script" .#fixture > out
expect plan auth-check verify substitute warm remote auth-check import root
reset
CACHE=miss bash "$script" .#fixture > out
expect plan auth-check verify remote auth-check import root
reset
CACHE=present bash "$script" .#fixture > out
expect plan auth-check remote auth-check import root
reset
DENIED=1 bash "$script" .#fixture > out
expect plan auth-check remote fetch auth-check seed remote auth-check import root
reset
DENIED=1 FETCHED=$JAY fail .#fixture
expect plan auth-check remote fetch
reset
WRONG_OUT=/nix/store/wrong fail .#fixture
expect plan auth-check remote
reset
FAIL_REMOTE=1 fail .#fixture
expect plan auth-check remote
reset
FAIL_COPY=1 fail .#fixture
expect plan auth-check remote auth-check import
reset
AUTH_REQUIRED=1 bash "$script" .#fixture > out
expect plan auth-check auth-prompt remote auth-check auth-prompt import root
reset
AUTH_REQUIRED=1 AUTH_FAIL=1 fail .#fixture
expect plan auth-check auth-prompt
reset
MISSING_DRV=1 fail .#fixture
expect plan
reset
NO_OUTPUT=1 fail .#fixture
expect plan
reset
MULTIPLE=1 fail .#fixture
test ! -e events
touch result
fail .#fixture
test ! -e events
reset
# Exercise the public recipe, including the real OS adapter and the remote
# adapter in the same invocation. Only the native commands are stubbed.
export OUT=$lifecycle_fixture
export TARGET=.#nixosConfigurations.fixture.config.system.build.toplevel
stub hostname 'echo fixture'
stub grep '
case "$*" in
  "-qvE ^[[:space:]]*(#|$) /etc/nix/machines") exit 0 ;;
  "-vE ^[[:space:]]*(#|$) /etc/nix/machines") echo "ssh-ng://nixbuilder@neko7 x86_64-linux /root/.ssh/neko7-nixbuilder 4 1 big-parallel - -" ;;
  *) exit 60 ;;
esac'
stub nh '
exec {contender}<.
if flock -n "$contender"; then echo "Activation escaped result ownership" >&2; exit 68; fi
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
cp "$justfile" justfile
printf 'fixture-response\nfixture-response\n' |
  TERM=xterm AUTH_REQUIRED=1 TTY_PROMPT=1 script -qec 'stty rows 30 cols 100; just switch' /dev/null > ui-log
if [[ -n ${OPERATOR_EVIDENCE:-} ]]; then cp ui-log "$OPERATOR_EVIDENCE/cold.ansi"; fi
expect resolve register plan auth-check auth-prompt remote auth-check auth-prompt import root nh
"$REAL_GREP" -F 'Building on neko7' ui-log >/dev/null
"$REAL_GREP" -F 'RX 500 Mbps' ui-log >/dev/null
"$REAL_GREP" -F 'CPU 40%' ui-log >/dev/null
"$REAL_GREP" -F 'RX 59.6 MiB observed over 1.0s' ui-log >/dev/null
"$REAL_GREP" -F 'Nix HTTP(obs)' ui-log >/dev/null
"$REAL_GREP" -F 'Nix HTTP (remote phase) | 29.8 MiB observed' ui-log >/dev/null
"$REAL_GREP" -F 'Importing system closure' ui-log >/dev/null
"$REAL_GREP" -F 'ffmpeg' ui-log >/dev/null
"$REAL_GREP" -F 'Switch complete' ui-log >/dev/null
if "$REAL_GREP" -F 'is not in the store' ui-log >/dev/null; then echo "Unexpected routine output" >&2; exit 1; fi
"$REAL_GREP" -F 'nixos-activation.service' ui-log >/dev/null
if "$REAL_GREP" -F 'Starting [systemd-run]' ui-log >/dev/null; then echo "Unexpected routine output" >&2; exit 1; fi
python3 - ui-log <<'CHECK'
import pathlib, sys
log = pathlib.Path(sys.argv[1]).read_text()
assert log.count("remote authentication: ") == 2, log
for suffix in log.split("remote authentication: ")[1:]:
    assert "\x1b[" not in suffix.split("authentication accepted", 1)[0], suffix
CHECK
rm events
export XDG_STATE_HOME="$scratch/profile-state"
TERM=dumb just switch --profile > profile-log 2>&1
expect resolve register plan root nh
python3 - <<'CHECK'
import json, os, pathlib
path, = pathlib.Path(os.environ["XDG_STATE_HOME"]).glob("nixfiles/operator/profile-*/profile.json")
r = json.loads(path.read_text())
assert r["complete"], r
assert [(p["name"], p["status"]) for p in r["phases"]] == [
    ("evaluation", "done"), ("remote", "skipped"), ("import", "skipped"),
    ("root", "done"), ("activation", "done")], r
assert [s["name"] for s in r["steps"]] == [
    "resolve (iets)", "register derivations (iets)", "inspect derivation", "local-root"], r
CHECK
rm events
TERM=xterm script -qec 'stty rows 30 cols 100; just build > ui-out' /dev/null > ui-hit
if [[ -n ${OPERATOR_EVIDENCE:-} ]]; then cp ui-hit "$OPERATOR_EVIDENCE/hit.ansi"; fi
expect resolve register plan root
test "$(cat ui-out)" = "$OUT"
"$REAL_GREP" -F 'System closure already available' ui-hit >/dev/null
if "$REAL_GREP" -F 'Importing system closure' ui-hit >/dev/null; then echo "Unexpected routine output" >&2; exit 1; fi
"$REAL_GREP" -F 'Build complete' ui-hit >/dev/null
rm events
TERM=xterm CURRENT_SAME=1 script -qec 'stty rows 30 cols 100; just switch' /dev/null > ui-switch-hit
expect resolve register plan root nh
if [[ -n ${OPERATOR_EVIDENCE:-} ]]; then cp ui-switch-hit "$OPERATOR_EVIDENCE/switch-hit.ansi"; fi
"$REAL_GREP" -F 'No package changes (same system closure)' ui-switch-hit >/dev/null
if "$REAL_GREP" -F 'PATHS:' ui-switch-hit >/dev/null; then echo "Unexpected routine output" >&2; exit 1; fi
reset
status=0
TERM=xterm FAIL_REMOTE=1 script -qec 'stty rows 30 cols 100; just switch' /dev/null > ui-fail || status=$?
if [[ -n ${OPERATOR_EVIDENCE:-} ]]; then cp ui-fail "$OPERATOR_EVIDENCE/fail.ansi"; fi
test "$status" = 70 || test "$status" = 1
# just maps recipe failures to its own status; the view retains the native code.
expect resolve register plan auth-check remote
"$REAL_GREP" -F 'Switch failed (exit 70,' ui-fail >/dev/null
python3 "$OPERATOR_DIR/test-progress.py" --screen ui-switch-hit ui-log ui-fail
reset
printf 'fixture-response\nfixture-response\n' |
  TERM=xterm AUTH_REQUIRED=1 TTY_PROMPT=1 script -qec 'stty rows 30 cols 100; just switch --profile' /dev/null > ui-profile
expect resolve register plan auth-check auth-prompt remote auth-check auth-prompt import root nh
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
"$REAL_GREP" -F 'Switch profile:' ui-profile >/dev/null
reset
TERM=xterm TELEMETRY_FAIL=1 script -qec 'stty rows 30 cols 100; just switch' /dev/null > ui-telemetry-fail
expect resolve register plan auth-check remote auth-check import root nh
"$REAL_GREP" -F 'telemetry unavailable' ui-telemetry-fail >/dev/null
"$REAL_GREP" -F 'Nix HTTP (remote phase) | 29.8 MiB observed' ui-telemetry-fail >/dev/null
"$REAL_GREP" -F 'Switch complete' ui-telemetry-fail >/dev/null
reset
python3 "$OPERATOR_DIR/test-progress.py" --exercise resize
expect resolve register plan auth-check remote auth-check import root nh
reset
python3 "$OPERATOR_DIR/test-progress.py" --exercise interrupt
expect resolve register plan auth-check remote
# Both routes must reject contention before work; plan is read-only.
reset
exec {held}<.
flock -n "$held"
fail .#fixture
test ! -e events
if bash tools/operator/os.sh switch > out; then exit 1; fi
test ! -e events
bash "$script" --plan .#fixture > out
expect plan
exec {held}<&-
reset
bash "$script" .#fixture > out
expect plan auth-check remote auth-check import root
echo 'Remote realisation boundary tests passed.'
