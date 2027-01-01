# Offline lifecycle adapter tests. The activation executable is a fixture;
# the real NH, daemon, and sudo are never called.
set -euo pipefail
export TERM=dumb
script=$(realpath "$1")
export OUT=$2
other=$3
[[ $OUT != "$other" ]]
scratch=$(mktemp -d)
trap 'rm -rf -- "$scratch"' EXIT
mkdir -p "$scratch/repo/modules/ops" "$scratch/bin"
cp -R --no-preserve=mode "$(dirname "$script")" "$scratch/repo/modules/ops/system"
cd "$scratch/repo"
export FIXTURE="$scratch" PATH="$scratch/bin:$PATH"
export TARGET=.#nixosConfigurations.fixture.config.system.build.toplevel
stub() {
  printf '#!%s\n%s\n' "$(type -P bash)" "$2" > "$scratch/bin/$1"
  chmod +x "$scratch/bin/$1"
}
stub hostname '[[ $* == -s ]] && echo fixture'
mkdir "$FIXTURE/profiles"
sed -i "s|/nix/var/nix/profiles|$FIXTURE/profiles|" modules/ops/system/store-policy.sh
stub grep '
[[ $* == "-qvE ^[[:space:]]*(#|$) /etc/nix/machines" ]] || exit 60
[[ ${REMOTE:-0} == 1 ]]
'
stub iets '
link=${@: -2:1}
echo iets >> "$FIXTURE/events"
if [[ ${NIXFILES_VERBOSE:-0} == 1 ]]; then
  [[ $* == "build --builder daemon --log-format bar --timings --out-link $link $TARGET" ]] || exit 61
elif [[ -n ${NIXFILES_UI_FD:-} ]]; then
  [[ $* == "build --builder daemon --log-format internal-json ${EXPECT_IMPURE:+--impure }--out-link $link $TARGET" ]] || exit 61
else
  [[ $* == "build --builder daemon --log-format bar ${EXPECT_IMPURE:+--impure }--out-link $link $TARGET" ]] || exit 61
fi
[[ ${FAIL_BUILD:-0} == 0 ]] || exit 62
if [[ -n ${BARRIER:-} ]]; then
  echo "$link" > "$BARRIER"
  read -r < "$BARRIER.release"
fi
if [[ -n ${BUILD_DELAY:-} ]]; then sleep "$BUILD_DELAY"; fi
ln -sfn "$OUT" "$link"
echo "${WRONG_OUT:-$OUT}"
'
stub nix '
if [[ $1 == shell ]]; then
  echo bootstrap >> "$FIXTURE/events"
  [[ $* == "shell --no-update-lock-file --no-write-lock-file --log-format bar-with-logs --impure .#operator-rom --command bash modules/ops/system/os.sh switch iets --impure" ]] || exit 63
  [[ ${NIXFILES_ROM_BOOTSTRAP:-0} == 1 ]] || exit 63
  export PATH="$BOOTSTRAP_FULL_PATH"
  exec "${@: -5}"
fi
link=${@: -2:1}
echo nix >> "$FIXTURE/events"
format=bar
if [[ -n ${NIXFILES_UI_FD:-} ]]; then format=internal-json; fi
[[ $* == "build --store daemon --log-format $format --no-update-lock-file --no-write-lock-file ${EXPECT_IMPURE:+--impure }--print-out-paths --out-link $link $TARGET" ]] || exit 63
[[ ${FAIL_BUILD:-0} == 0 ]] || exit 64
ln -sfn "$OUT" "$link"
echo "${WRONG_OUT:-$OUT}"
'
stub nix-store '
if [[ $3 == --realise ]]; then
  [[ $* == "--store daemon --realise $OUT --add-root $PWD/result --indirect" ]] || exit 70
  ln -sfn "$OUT" "$6"
  exit
fi
echo valid >> "$FIXTURE/events"
[[ $* == "--store daemon --check-validity $OUT" && ${INVALID:-0} == 0 ]]
'
stub nh '
exec {contender}<"$FIXTURE/profiles"
if flock -n "$contender"; then echo "Activation escaped host lock" >&2; exit 68; fi
echo "nh $2" >> "$FIXTURE/events"
[[ $1 == os && ( $2 == switch || $2 == boot ) && $3 == "$OUT" ]] || exit 67
echo "${*:4}" > "$FIXTURE/nh-flags"
if [[ -n ${NH_BARRIER:-} ]]; then
  echo "$3" > "$NH_BARRIER"
  read -r < "$NH_BARRIER.release"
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
cat > modules/ops/system/remote-realise.sh <<'REMOTE'
remote_realise() (
set -euo pipefail
echo "remote $1 $2 $3" >> "$FIXTURE/events"
if [[ -z $4 ]]; then
  echo '{"fixture":true}'
  exit 0
fi
[[ ${FAIL_BUILD:-0} == 0 ]] || exit 66
ln -sfn "$OUT" "$4"
echo "${WRONG_OUT:-$OUT}"
)
REMOTE

run() { bash modules/ops/system/os.sh "$@"; }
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

# Substitute both system paths before touching generations. Elevation only runs the stub.
sed -i -e "s|/nix/var/nix/profiles/system|$FIXTURE/profiles/system|g" \
  -e "s|/run/current-system/sw/bin/nixos-rebuild|$FIXTURE/bin/nixos-rebuild|g" \
  -e "s|/run/current-system|$FIXTURE/current|g" modules/ops/system/os.sh
export GENERATIONS='[{"generation":5,"current":true},{"generation":10,"current":false},
  {"generation":2,"current":false},{"generation":1,"current":false}]'
stub nixos-rebuild '
[[ $* == "list-generations --json" ]] || exit 69
echo "$GENERATIONS"
exit "${LIST_STATUS:-0}"
'
stub sudo '
[[ $* == "-- $FIXTURE/bin/nixos-rebuild switch --rollback" ]] || exit 70
exec {contender}<"$FIXTURE/profiles"
if flock -n "$contender"; then exit 71; fi
echo rollback >> "$FIXTURE/events"
[[ -z ${FAIL_RECOVERY:-} ]] || exit 72
ln -sfn system-2-link "$FIXTURE/profiles/system"
[[ -n ${SKIP_ACTIVATION:-} ]] || ln -sfn "$FIXTURE/profiles/system-2-link" "$FIXTURE/current"
'
ln -s "$OUT" "$FIXTURE/profiles/system-5-link"
ln -s system-5-link "$FIXTURE/profiles/system"
ln -s "$other" "$FIXTURE/current"
fail switch --rollback fixture 2
ln -sfn "$OUT" "$FIXTURE/current"
fail switch --rollback
fail switch --rollback fixture
fail switch --rollback fixture 2 --impure
fail switch --rollback other 2
fail switch --rollback fixture 5
fail switch --rollback fixture 2
ln -s "$other" "$FIXTURE/profiles/system-2-link"
ln -s "$other" "$FIXTURE/profiles/system-1-link"
ln -s "$OUT" "$FIXTURE/profiles/system-10-link"
fail switch --rollback fixture 1
fail switch --rollback fixture 10
fail switch --rollback fixture 02
LIST_STATUS=1 fail switch --rollback fixture 2
for invalid in 'bad json' "$GENERATIONS $GENERATIONS" \
  '[{"generation":2,"current":false},{"generation":5,"current":false}]' \
  '[{"generation":2,"current":false},{"generation":5,"current":true},{"generation":10,"current":true}]' \
  '[{"generation":2,"current":false},{"generation":10,"current":true}]' \
  '[{"generation":5,"current":true}]'; do
  GENERATIONS="$invalid" fail switch --rollback fixture 2
done
for invalid in '{"generation":2,"current":false}' '{"generation":"1","current":false}' \
  '{"generation":1.5,"current":false}' '{"generation":0,"current":false}' \
  '{"generation":1,"current":"false"}' '{}'; do
  GENERATIONS="[${invalid},${GENERATIONS#\[}" fail switch --rollback fixture 2
done
mkdir -p "$scratch/wrong-host/bin"
ln -s "$other/bin/switch-to-configuration" "$scratch/wrong-host/bin/switch-to-configuration"
ln -sfn "$scratch/wrong-host" "$FIXTURE/profiles/system-2-link"
fail switch --rollback fixture 2
ln -sfn "$other" "$FIXTURE/profiles/system-2-link"
[[ ! -e $FIXTURE/events ]]
FAIL_RECOVERY=1 fail switch --rollback fixture 2
expect rollback
reset
SKIP_ACTIVATION=1 fail switch --rollback fixture 2
expect rollback
reset
ln -sfn system-5-link "$FIXTURE/profiles/system"
run switch --rollback fixture 2
expect rollback
reset

test "$(run plan)" = '{"fixture":true}'
expect "remote $TARGET iets out"
reset
run build > "$FIXTURE/stdout"
expect iets valid
test "$(cat "$FIXTURE/stdout")" = "$OUT"
reset
run switch
[[ $(cat "$FIXTURE/nh-flags") == "--no-rom --offline"* ]]
expect iets valid 'nh switch'
reset
EXPECT_IMPURE=1 run switch --impure
expect iets valid 'nh switch'
[[ $(cat "$FIXTURE/nh-flags") == "--no-rom --offline"* ]]
reset
EXPECT_IMPURE=1 run switch nix --impure
expect nix valid 'nh switch'
reset
run boot nix
expect nix valid 'nh boot'
reset
export XDG_STATE_HOME="$scratch/state"
run switch --profile > "$FIXTURE/profile-out" 2> "$FIXTURE/profile-log"
expect iets valid 'nh switch'
python3 - <<'CHECK'
import json, os, pathlib
path, = pathlib.Path(os.environ["XDG_STATE_HOME"]).glob("nixfiles/operator/profile-*/profile.json")
r = json.loads(path.read_text())
assert r["complete"] and r["exit_status"] == 0, r
assert [p["name"] for p in r["phases"]] == ["local", "activation"], r
assert all(p["status"] == "done" for p in r["phases"]), r
assert r["elapsed_ms"] == r["unattributed_ms"] + sum(p["elapsed_ms"] for p in r["phases"]), r
assert r["steps"][0]["name"] == "local-realisation (iets)", r
assert not path.with_name("events").exists()
CHECK
reset
status=0
FAIL_NH=1 run switch nix --profile > "$FIXTURE/profile-out" 2> "$FIXTURE/profile-log" || status=$?
test "$status" = 42
expect nix valid 'nh switch'
python3 - <<'CHECK'
import json, os, pathlib
reports = [json.loads(p.read_text()) for p in pathlib.Path(os.environ["XDG_STATE_HOME"]).glob("nixfiles/operator/profile-*/profile.json")]
r, = [r for r in reports if r["exit_status"] == 42]
assert not r["complete"] and r["phases"][-1]["status"] == "incomplete", r
assert r["evaluator"] == "nix", r
CHECK
reset
fail switch --profile --profile
test ! -e "$FIXTURE/events"
fail switch --impure --impure
fail switch --
fail switch -- --unknown
fail switch --impure --unknown
test ! -e "$FIXTURE/events"
fail build --profile
test ! -e "$FIXTURE/events"
reset
REMOTE=1 run build
expect "remote $TARGET iets out" valid
reset
REMOTE=1 run switch
expect "remote $TARGET iets out" valid 'nh switch'
reset
REMOTE=1 run boot nix
expect "remote $TARGET nix out" valid 'nh boot'
reset
ln -s "$OUT" result
FAIL_BUILD=1 fail switch
expect iets
reset
REMOTE=1 FAIL_BUILD=1 fail switch
expect "remote $TARGET iets out"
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
printf 'fixture-response\n' | TERM=xterm TTY_PROMPT=1 script -qec 'stty rows 30 cols 100; bash modules/ops/system/os.sh switch' /dev/null > "$FIXTURE/tty"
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
TERM=xterm EXPECT_IMPURE=1 script -qec 'stty rows 30 cols 100; export PATH="$BOOTSTRAP_PATH"; bash modules/ops/system/os.sh switch --impure' /dev/null > "$FIXTURE/first-use"
expect bootstrap iets valid 'nh switch'
case "$(cat "$FIXTURE/first-use")" in
  *"Preparing build monitor (first use)"*"Switch complete ("*) ;;
  *) exit 83 ;;
esac
reset
status=0
TERM=xterm FAIL_NH=1 script -qec 'stty rows 30 cols 100; bash modules/ops/system/os.sh switch' /dev/null > "$FIXTURE/tty-failure" || status=$?
test "$status" = 42
expect iets valid 'nh switch'
case "$(cat "$FIXTURE/tty-failure")" in
  *"Full NH transcript:"*"error: fixture activation failed"*"Switch failed (exit 42,"*) ;;
  *) exit 82 ;;
esac
reset
NH_ELEVATION_STRATEGY=sudo run switch
expect iets valid 'nh switch'
test -z "$(cat "$FIXTURE/nh-flags")"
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
reset
for id in a b nh; do mkfifo "$scratch/$id" "$scratch/$id.release"; done
BARRIER="$scratch/a" NH_BARRIER="$scratch/nh" timeout 30 bash modules/ops/system/os.sh switch > /dev/null & first=$!
BARRIER="$scratch/b" OUT="$other" timeout 30 bash modules/ops/system/os.sh build > "$scratch/b.out" & second=$!
first_link=$(timeout 20 head -n1 "$scratch/a")
second_link=$(timeout 20 head -n1 "$scratch/b")
[[ $first_link != "$second_link" ]]
echo go > "$scratch/a.release"
nh_output=$(timeout 20 head -n1 "$scratch/nh")
[[ $(readlink result) == "$OUT" ]]
echo go > "$scratch/b.release"
wait "$second"
[[ $(cat "$scratch/b.out") == "$other" && $(readlink result) == "$other" ]]
[[ $nh_output == "$OUT" && $(readlink "$first_link") == "$OUT" && ! -L $second_link ]]
gc_test=$(dirname "$script")/test-store-gc.sh
bash "$gc_test" "$PWD/modules/ops/system/store-policy.sh" "$PWD/modules/ops/system/store-gc.sh" busy
echo go > "$scratch/nh.release"
wait "$first"
[[ $(readlink result) == "$other" && ! -L $first_link ]]

# Another checkout owns activation, but independent builds can finish.
reset
exec {held}<"$FIXTURE/profiles"
flock -n "$held"
fail switch
expect iets valid
reset
fail switch --rollback fixture 2
[[ ! -e $FIXTURE/events ]]
run build
expect iets valid
exec {held}<&-
reset
# A signal to the renderer alone must close the next-stage admission
# channel and reap its adapter, even when the build is still in flight.
python3 - <<'CANCEL'
import os, pathlib, signal, subprocess, time
events = pathlib.Path(os.environ["FIXTURE"]) / "events"
proc = subprocess.Popen(
    ["python3", "modules/ops/system/progress.py", "modules/ops/system/os.sh", "switch", "iets"],
    env=dict(os.environ, BUILD_DELAY="0.8"),
    stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True,
)
try:
    deadline = time.monotonic() + 6
    while not events.exists() and proc.poll() is None and time.monotonic() < deadline:
        time.sleep(0.02)
    assert events.exists(), "build did not start"
    proc.send_signal(signal.SIGINT)
    stdout, stderr = proc.communicate(timeout=10)
    assert proc.returncode == 130, (proc.returncode, stdout, stderr)
    assert "nh " not in events.read_text(), events.read_text()
    assert "Switch complete" not in stderr, stderr
finally:
    if proc.poll() is None:
        proc.kill()
        proc.wait()
CANCEL
# Use an isolated PTY for actual terminal resize and Ctrl-C delivery.
python3 - <<'TERMINAL'
import errno, fcntl, os, pathlib, pty, select, signal, struct, termios, time

events = pathlib.Path(os.environ["FIXTURE"]) / "events"

def terminal_case(cancel):
    events.unlink(missing_ok=True)
    pathlib.Path("result").unlink(missing_ok=True)
    pid, fd = pty.fork()
    if pid == 0:
        os.environ.update(TERM="xterm", BUILD_DELAY="2.5")
        os.execvp("bash", ["bash", "modules/ops/system/os.sh", "switch", "iets"])
    status = None
    chunks = []
    start = time.monotonic()
    changed = None
    expanded = False
    def resize(rows, cols):
        fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", rows, cols, 0, 0))
    try:
        resize(30, 100)
        while time.monotonic() - start < 10:
            if select.select([fd], [], [], 0.05)[0]:
                try:
                    chunks.append(os.read(fd, 65536))
                except OSError as e:
                    if e.errno != errno.EIO:
                        raise
            if changed is None and events.exists():
                changed = time.monotonic()
                if cancel:
                    os.write(fd, bytes([3]))
                else:
                    resize(8, 30)
            if not cancel and changed is not None and not expanded and time.monotonic() - changed > 0.6:
                resize(30, 100)
                expanded = True
            result = os.waitpid(pid, os.WNOHANG)
            if result[0]:
                status = os.waitstatus_to_exitcode(result[1])
                # Drain terminal output already queued before the process exit.
                while select.select([fd], [], [], 0)[0]:
                    try:
                        data = os.read(fd, 65536)
                        if not data:
                            break
                        chunks.append(data)
                    except OSError as e:
                        if e.errno != errno.EIO:
                            raise
                        break
                break
        output = b"".join(chunks).decode(errors="replace")
        assert changed is not None and status is not None, (status, output)
        if cancel:
            assert status == 130 and "nh " not in events.read_text(), (status, output, events.read_text())
            assert "Switch complete" not in output, output
        else:
            assert expanded and status == 0 and "Switch complete" in output, (status, output)
            assert events.read_text().splitlines() == ["iets", "valid", "nh switch"]
    finally:
        os.close(fd)
        if status is None:
            # This test created the isolated session and owns its process group.
            try:
                os.killpg(pid, signal.SIGKILL)
            except ProcessLookupError:
                pass
            os.waitpid(pid, 0)

terminal_case(False)
terminal_case(True)
print("PTY resize and terminal Ctrl-C contracts passed")
TERMINAL
echo 'NixOS lifecycle adapter tests passed'
