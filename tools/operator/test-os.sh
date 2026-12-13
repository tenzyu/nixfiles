# Offline lifecycle adapter tests. The activation executable is a fixture;
# the real NH, daemon, and sudo are never called.
set -euo pipefail
export TERM=dumb
script=$(realpath "$1")
export OUT=$2
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
mkdir -p "$scratch/repo/tools/operator" "$scratch/bin"
cp "$script" "$scratch/repo/tools/operator/os.sh"
cp "$(dirname "$script")/phase.sh" "$(dirname "$script")/progress.py" "$scratch/repo/tools/operator/"
cd "$scratch/repo"
export FIXTURE="$scratch" PATH="$scratch/bin:$PATH"
export TARGET=.#nixosConfigurations.fixture.config.system.build.toplevel
stub() {
  printf '#!%s\n%s\n' "$(type -P bash)" "$2" > "$scratch/bin/$1"
  chmod +x "$scratch/bin/$1"
}
stub hostname '[[ $* == -s ]] && echo fixture'
stub grep '
[[ $* == "-qvE ^[[:space:]]*(#|$) /etc/nix/machines" ]] || exit 60
[[ ${REMOTE:-0} == 1 ]]
'
stub iets '
echo iets >> "$FIXTURE/events"
if [[ ${NIXFILES_VERBOSE:-0} == 1 ]]; then
  [[ $* == "build --builder daemon --log-format bar --timings --out-link result $TARGET" ]] || exit 61
elif [[ -n ${NIXFILES_UI_FD:-} ]]; then
  [[ $* == "build --builder daemon --log-format internal-json --out-link result $TARGET" ]] || exit 61
else
  [[ $* == "build --builder daemon --log-format bar --out-link result $TARGET" ]] || exit 61
fi
[[ ${FAIL_BUILD:-0} == 0 ]] || exit 62
ln -sfn "$OUT" result
echo "${WRONG_OUT:-$OUT}"
'
stub nix '
if [[ $1 == shell ]]; then
  echo bootstrap >> "$FIXTURE/events"
  [[ $* == "shell --no-update-lock-file --no-write-lock-file --log-format bar-with-logs .#operator-rom --command bash tools/operator/os.sh switch iets" ]] || exit 63
  [[ ${NIXFILES_ROM_BOOTSTRAP:-0} == 1 ]] || exit 63
  export PATH="$BOOTSTRAP_FULL_PATH"
  exec bash tools/operator/os.sh switch iets
fi
echo nix >> "$FIXTURE/events"
format=bar
if [[ -n ${NIXFILES_UI_FD:-} ]]; then format=internal-json; fi
[[ $* == "build --store daemon --log-format $format --no-update-lock-file --no-write-lock-file --print-out-paths --out-link result $TARGET" ]] || exit 63
[[ ${FAIL_BUILD:-0} == 0 ]] || exit 64
ln -sfn "$OUT" result
echo "${WRONG_OUT:-$OUT}"
'
stub nix-store '
echo valid >> "$FIXTURE/events"
[[ $* == "--store daemon --check-validity $OUT" && ${INVALID:-0} == 0 ]]
'
stub nh '
echo "nh $2" >> "$FIXTURE/events"
[[ $1 == os && ( $2 == switch || $2 == boot ) && $3 == "$OUT" ]] || exit 67
if [[ ${NIXFILES_VERBOSE:-0} != 1 && -z ${NH_ASK:-} ]]; then
  [[ $4 == --no-rom && $5 == --offline ]] || exit 67
fi
printf "> Building NixOS configuration\n"
if [[ ${TTY_PROMPT:-0} == 1 ]]; then
  printf "fixture authentication: " >/dev/tty
  read -r response </dev/tty
  [[ $response == fixture-response ]] || exit 81
  printf "\nfixture authentication complete\n" >/dev/tty
fi
echo "PATHS: 1 -> 2 (+1, -0)"
echo "Starting [systemd-run] $OUT/bin/switch-to-configuration test..."
echo "Started [systemd-run] $OUT/bin/switch-to-configuration test."
echo "Checking switch inhibitors... done"
echo "setting up /etc..."
echo "restarting the following units: example.service"
echo "warning: fixture warning" >&2
echo "nixos-rebuild-switch-to-configuration.service: Deactivated successfully."
echo "nixos-rebuild-switch-to-configuration.service: Consumed 192ms CPU time over 1.528s wall clock time, 13.7M memory peak, 2.2M read from disk, 52K written to disk."
if [[ ${FAIL_NH:-0} == 1 ]]; then
  echo "error: fixture activation failed" >&2
  exit 42
fi
'
cat > tools/operator/remote-realise.sh <<'REMOTE'
set -euo pipefail
echo "remote $*" >> "$FIXTURE/events"
if [[ $1 == --plan ]]; then
  echo '{"fixture":true}'
  exit 0
fi
[[ $* == "--iets $TARGET" || $* == "$TARGET" ]] || exit 65
[[ ${FAIL_BUILD:-0} == 0 ]] || exit 66
ln -sfn "$OUT" result
echo "${WRONG_OUT:-$OUT}"
REMOTE

run() { bash tools/operator/os.sh "$@"; }
reset() { rm -f "$FIXTURE/events" result; }
expect() {
  printf '%s\n' "$@" > "$FIXTURE/expected"
  cmp "$FIXTURE/expected" "$FIXTURE/events"
}
fail() {
  if run "$@" > "$FIXTURE/stdout"; then
    echo 'unexpected lifecycle success' >&2
    exit 1
  fi
}

test "$(run plan)" = '{"fixture":true}'
expect "remote --plan --iets $TARGET"
reset
run build > "$FIXTURE/stdout"
expect iets valid
test "$(cat "$FIXTURE/stdout")" = "$OUT"
reset
run switch
expect iets valid 'nh switch'
reset
run boot nix
expect nix valid 'nh boot'
reset
REMOTE=1 run build
expect "remote --iets $TARGET" valid
reset
REMOTE=1 run switch
expect "remote --iets $TARGET" valid 'nh switch'
reset
REMOTE=1 run boot nix
expect "remote $TARGET" valid 'nh boot'
reset
ln -s "$OUT" result
FAIL_BUILD=1 fail switch
expect iets
reset
REMOTE=1 FAIL_BUILD=1 fail switch
expect "remote --iets $TARGET"
reset
WRONG_OUT=/nix/store/wrong fail switch
expect iets
reset
INVALID=1 fail switch
expect iets valid
reset
touch result
fail boot
test ! -e "$FIXTURE/events"
reset
fail switch unknown
test ! -e "$FIXTURE/events"
fail garbage
test ! -e "$FIXTURE/events"
reset
run switch > "$FIXTURE/compact" 2>&1
expect iets valid 'nh switch'
# Match only exact known routine lines; real warnings and unit changes remain.
case "$(cat "$FIXTURE/compact")" in *"Building NixOS configuration"*|*"Starting [systemd-run]"*|*"Consumed 192ms"*|*"setting up /etc..."*) exit 74 ;; esac
test "$(sed -n '/^PATHS: 1 -> 2 (+1, -0)$/p' "$FIXTURE/compact")" = 'PATHS: 1 -> 2 (+1, -0)'
test "$(sed -n '/^warning: fixture warning$/p' "$FIXTURE/compact")" = 'warning: fixture warning'
test "$(sed -n '/^restarting the following units: example.service$/p' "$FIXTURE/compact")" = 'restarting the following units: example.service'
test "$(sed -n '/^==> activation (switch) \.\.\.$/p' "$FIXTURE/compact")" = '==> activation (switch) ...'
test "$(sed -n '/^==> fixture: switch complete$/p' "$FIXTURE/compact")" = '==> fixture: switch complete'
reset
printf 'fixture-response\n' | TERM=xterm TTY_PROMPT=1 script -qec 'stty rows 30 cols 100; bash tools/operator/os.sh switch' /dev/null > "$FIXTURE/tty"
expect iets valid 'nh switch'
case "$(cat "$FIXTURE/tty")" in
  *"Starting [systemd-run]"*|*"Consumed 192ms"*|*"setting up /etc..."*) exit 79 ;;
esac
case "$(cat "$FIXTURE/tty")" in
  *"fixture authentication: "*"fixture authentication complete"*"warning: fixture warning"*"Switch complete ("*) ;;
  *) exit 80 ;;
esac
reset
# First invocation on the previous generation, without the new monitor.
# The package acquisition boundary is a fixture; the subsequent monitor
# and the complete interactive command run normally.
export BOOTSTRAP_FULL_PATH="$PATH" BOOTSTRAP_PATH="$scratch/bootstrap-bin"
mkdir -p "$BOOTSTRAP_PATH"
for bin in bash python3 dirname hostname iets nix; do
  ln -s "$(type -P "$bin")" "$BOOTSTRAP_PATH/$bin"
done
TERM=xterm script -qec 'stty rows 30 cols 100; export PATH="$BOOTSTRAP_PATH"; bash tools/operator/os.sh switch' /dev/null > "$FIXTURE/first-use"
expect bootstrap iets valid 'nh switch'
case "$(cat "$FIXTURE/first-use")" in
  *"Preparing build monitor (first use)"*"Switch complete ("*) ;;
  *) exit 83 ;;
esac
reset
status=0
TERM=xterm FAIL_NH=1 script -qec 'stty rows 30 cols 100; bash tools/operator/os.sh switch' /dev/null > "$FIXTURE/tty-failure" || status=$?
test "$status" = 42
expect iets valid 'nh switch'
case "$(cat "$FIXTURE/tty-failure")" in
  *"Full NH transcript:"*"error: fixture activation failed"*"Switch failed (exit 42,"*) ;;
  *) exit 82 ;;
esac
reset
NIXFILES_VERBOSE=1 run switch > "$FIXTURE/verbose" 2>&1
case "$(cat "$FIXTURE/verbose")" in *"Starting [systemd-run]"*"Consumed 192ms"*) ;; *) exit 75 ;; esac
reset
NH_ASK=true run boot > "$FIXTURE/ask" 2>&1
case "$(cat "$FIXTURE/ask")" in *"Starting [systemd-run]"*) ;; *) exit 76 ;; esac
reset
status=0
FAIL_NH=1 run switch > "$FIXTURE/failed" 2>&1 || status=$?
test "$status" = 42
expect iets valid 'nh switch'
case "$(cat "$FIXTURE/failed")" in *"Full NH transcript:"*"Starting [systemd-run]"*"error: fixture activation failed"*) ;; *) exit 77 ;; esac
case "$(cat "$FIXTURE/failed")" in *"switch complete"*) exit 78 ;; esac
echo 'NixOS lifecycle adapter tests passed'
