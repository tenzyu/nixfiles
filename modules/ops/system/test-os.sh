# Offline lifecycle adapter tests. Never invokes real NH, daemon, or sudo.
set -euo pipefail
script=$(realpath "$1"); export OUT=$2; other=$3; [[ $OUT != "$other" ]]
source "$(dirname "$script")/_test-stubs.sh"
init_fixture "$(dirname "$script")"
export TARGET=.#nixosConfigurations.fixture.config.system.build.toplevel
stub hostname '[[ $* == -s ]] && echo fixture'
stub_grep local; stub_iets os; stub_nix os; stub_nix_store os; stub_nh os; stub_sudo os
cat > modules/ops/system/remote-realise.sh <<'REMOTE'
remote_realise() ( set -euo pipefail; echo "remote $1 $2 $3" >> "$FIXTURE/events"
  [[ -n $4 ]] || { echo '{"fixture":true}'; exit 0; }; [[ ${FAIL_BUILD:-0} == 0 ]] || exit 66
  ln -sfn "$OUT" "$4"; echo "${WRONG_OUT:-$OUT}"; )
REMOTE

run() { bash modules/ops/system/os.sh "$@"; }
fail() { fail_cmd run "$@"; }
os_case() { local -a a=(); while [[ $1 != -- ]]; do a+=("$1"); shift; done; shift; reset_fixture; run "${a[@]}" > "$FIXTURE/stdout"; expect "$@"; }

sed -i -e "s|/nix/var/nix/profiles/system|$FIXTURE/profiles/system|g" \
  -e "s|/run/current-system/sw/bin/nixos-rebuild|$FIXTURE/bin/nixos-rebuild|g" \
  -e "s|/run/current-system|$FIXTURE/current|g" modules/ops/system/os.sh
export GENERATIONS='[{"generation":5,"current":true},{"generation":10,"current":false},{"generation":2,"current":false},{"generation":1,"current":false}]'
stub nixos-rebuild '[[ $* == "list-generations --json" ]] || exit 69; echo "$GENERATIONS"; exit "${LIST_STATUS:-0}"'

ln -s "$OUT" "$FIXTURE/profiles/system-5-link"; ln -s system-5-link "$FIXTURE/profiles/system"; ln -s "$other" "$FIXTURE/current"
fail switch --rollback fixture 2
ln -sfn "$OUT" "$FIXTURE/current"
for bad in "" "fixture" "fixture 2 --impure" "other 2" "fixture 5" "fixture 2"; do fail switch --rollback $bad; done
ln -s "$other" "$FIXTURE/profiles/system-2-link"; ln -s "$other" "$FIXTURE/profiles/system-1-link"; ln -s "$OUT" "$FIXTURE/profiles/system-10-link"
for bad in 1 10 02; do fail switch --rollback fixture "$bad"; done
LIST_STATUS=1 fail switch --rollback fixture 2
for invalid in 'bad json' "$GENERATIONS $GENERATIONS" '[{"generation":2,"current":false},{"generation":5,"current":false}]' \
  '[{"generation":2,"current":false},{"generation":5,"current":true},{"generation":10,"current":true}]' \
  '[{"generation":2,"current":false},{"generation":10,"current":true}]' '[{"generation":5,"current":true}]'; do
  GENERATIONS="$invalid" fail switch --rollback fixture 2
done
for invalid in '{"generation":2,"current":false}' '{"generation":"1","current":false}' '{"generation":1.5,"current":false}' \
  '{"generation":0,"current":false}' '{"generation":1,"current":"false"}' '{}'; do
  GENERATIONS="[${invalid},${GENERATIONS#\[}" fail switch --rollback fixture 2
done
mkdir -p "$scratch/wrong-host/bin"
ln -s "$other/bin/switch-to-configuration" "$scratch/wrong-host/bin/switch-to-configuration"
ln -sfn "$scratch/wrong-host" "$FIXTURE/profiles/system-2-link"; fail switch --rollback fixture 2
ln -sfn "$other" "$FIXTURE/profiles/system-2-link"; [[ ! -e $FIXTURE/events ]]
FAIL_RECOVERY=1 fail switch --rollback fixture 2; expect rollback; reset_fixture
SKIP_ACTIVATION=1 fail switch --rollback fixture 2; expect rollback; reset_fixture
ln -sfn system-5-link "$FIXTURE/profiles/system"; os_case switch --rollback fixture 2 -- rollback

os_case plan -- "remote $TARGET iets out"; [[ $(cat "$FIXTURE/stdout") == '{"fixture":true}' ]]
os_case build -- iets valid; [[ $(cat "$FIXTURE/stdout") == "$OUT" ]]
os_case switch -- iets valid 'nh switch'; [[ $(cat "$FIXTURE/nh-flags") == "--no-rom --offline"* ]]
EXPECT_IMPURE=1 os_case switch --impure -- iets valid 'nh switch'; [[ $(cat "$FIXTURE/nh-flags") == "--no-rom --offline"* ]]
EXPECT_IMPURE=1 os_case switch nix --impure -- nix valid 'nh switch'
os_case boot nix -- nix valid 'nh boot'

export XDG_STATE_HOME="$scratch/state"
reset_fixture; run switch --profile > "$FIXTURE/profile-out" 2> "$FIXTURE/profile-log"; expect iets valid 'nh switch'
check_profile 'r,=reports; assert r["complete"] and r["exit_status"]==0 and [(p["name"],p["status"]) for p in r["phases"]]==[("local","done"),("activation","done")] and r["elapsed_ms"]==r["unattributed_ms"]+sum(p["elapsed_ms"] for p in r["phases"]) and r["steps"][0]["name"]=="local-realisation (iets)" and not paths[0].with_name("events").exists(), r'
reset_fixture; status=0; FAIL_NH=1 run switch nix --profile > "$FIXTURE/profile-out" 2> "$FIXTURE/profile-log" || status=$?
test "$status" = 42; expect nix valid 'nh switch'
check_profile 'r,=[r for r in reports if r["exit_status"]==42]; assert not r["complete"] and r["phases"][-1]["status"]=="incomplete" and r["evaluator"]=="nix", r'

reset_fixture
for bad in "switch --profile --profile" "switch --impure --impure" "switch --" "switch -- --unknown" "switch --impure --unknown" "build --profile" "switch unknown" "garbage"; do
  fail $bad; test ! -e "$FIXTURE/events"
done
REMOTE=1 os_case build -- "remote $TARGET iets out" valid
REMOTE=1 os_case switch -- "remote $TARGET iets out" valid 'nh switch'
REMOTE=1 os_case boot nix -- "remote $TARGET nix out" valid 'nh boot'
reset_fixture; ln -s "$OUT" result; FAIL_BUILD=1 fail switch; expect iets
reset_fixture; REMOTE=1 FAIL_BUILD=1 fail switch; expect "remote $TARGET iets out"
reset_fixture; WRONG_OUT=/nix/store/wrong fail switch; expect iets
reset_fixture; INVALID=1 fail switch; expect iets valid
reset_fixture; touch result; fail boot; test ! -e "$FIXTURE/events"

reset_fixture; run switch > "$FIXTURE/compact" 2>&1; expect iets valid 'nh switch'
reject_text "$FIXTURE/compact" "Building NixOS configuration" "Starting [systemd-run]" "Consumed 192ms" "setting up /etc..."
require_text "$FIXTURE/compact" 'PATHS: 1 -> 2 (+1, -0)' 'warning: fixture warning' \
  'restarting the following units: example.service' '==> activation (switch) ...' '==> fixture: switch complete'

reset_fixture; printf 'fixture-response\n' | TTY_PROMPT=1 capture_ui "$FIXTURE/tty" 'bash modules/ops/system/os.sh switch'
expect iets valid 'nh switch'
reject_text "$FIXTURE/tty" "Starting [systemd-run]" "Consumed 192ms" "setting up /etc..."
require_text "$FIXTURE/tty" "fixture authentication: " "fixture authentication complete" "warning: fixture warning" "Switch complete ("

reset_fixture; export BOOTSTRAP_FULL_PATH="$PATH" BOOTSTRAP_PATH="$scratch/bootstrap-bin"; mkdir -p "$BOOTSTRAP_PATH"
for bin in bash python3 dirname hostname iets nix; do ln -s "$(type -P "$bin")" "$BOOTSTRAP_PATH/$bin"; done
EXPECT_IMPURE=1 capture_ui "$FIXTURE/first-use" 'export PATH="$BOOTSTRAP_PATH"; bash modules/ops/system/os.sh switch --impure'
expect bootstrap iets valid 'nh switch'
require_text "$FIXTURE/first-use" "Preparing build monitor (first use)" "Switch complete ("

reset_fixture; status=0; FAIL_NH=1 capture_ui "$FIXTURE/tty-failure" 'bash modules/ops/system/os.sh switch' || status=$?
test "$status" = 42; expect iets valid 'nh switch'
require_text "$FIXTURE/tty-failure" "Full NH transcript:" "error: fixture activation failed" "Switch failed (exit 42,"

NH_ELEVATION_STRATEGY=sudo os_case switch -- iets valid 'nh switch'; test -z "$(cat "$FIXTURE/nh-flags")"
reset_fixture; NIXFILES_VERBOSE=1 run switch > "$FIXTURE/verbose" 2>&1; require_text "$FIXTURE/verbose" "Starting [systemd-run]" "Consumed 192ms"
reset_fixture; NH_ASK=true run boot > "$FIXTURE/ask" 2>&1; require_text "$FIXTURE/ask" "Starting [systemd-run]"
reset_fixture; status=0; FAIL_NH=1 run switch > "$FIXTURE/failed" 2>&1 || status=$?
test "$status" = 42; expect iets valid 'nh switch'
require_text "$FIXTURE/failed" "Full NH transcript:" "Starting [systemd-run]" "error: fixture activation failed"
reject_text "$FIXTURE/failed" "switch complete"

reset_fixture; for id in a b nh; do mkfifo "$scratch/$id" "$scratch/$id.release"; done
BARRIER="$scratch/a" NH_BARRIER="$scratch/nh" timeout 30 bash modules/ops/system/os.sh switch > /dev/null & first=$!
BARRIER="$scratch/b" OUT="$other" timeout 30 bash modules/ops/system/os.sh build > "$scratch/b.out" & second=$!
first_link=$(timeout 20 head -n1 "$scratch/a"); second_link=$(timeout 20 head -n1 "$scratch/b"); [[ $first_link != "$second_link" ]]
echo go > "$scratch/a.release"; nh_output=$(timeout 20 head -n1 "$scratch/nh"); [[ $(readlink result) == "$OUT" ]]
echo go > "$scratch/b.release"; wait "$second"
[[ $(cat "$scratch/b.out") == "$other" && $(readlink result) == "$other" && $nh_output == "$OUT" && $(readlink "$first_link") == "$OUT" && ! -L $second_link ]]
bash "$(dirname "$script")/test-store-gc.sh" "$PWD/modules/ops/system/store-policy.sh" "$PWD/modules/ops/system/store-gc.sh" busy
echo go > "$scratch/nh.release"; wait "$first"; [[ $(readlink result) == "$other" && ! -L $first_link ]]

reset_fixture; exec {held}<"$FIXTURE/profiles"; flock -n "$held"
fail switch; expect iets valid
reset_fixture; fail switch --rollback fixture 2; [[ ! -e $FIXTURE/events ]]
os_case build -- iets valid
exec {held}<&-; reset_fixture

python3 - <<'TERMINAL'
import errno, fcntl, os, pathlib, pty, select, signal, struct, subprocess, termios, time
events = pathlib.Path(os.environ["FIXTURE"]) / "events"
proc = subprocess.Popen(["python3", "modules/ops/system/progress.py", "modules/ops/system/os.sh", "switch", "iets"],
    env=dict(os.environ, BUILD_DELAY="0.8"), stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
try:
    end = time.monotonic() + 6
    while not events.exists() and proc.poll() is None and time.monotonic() < end: time.sleep(0.02)
    assert events.exists(), "build did not start"
    proc.send_signal(signal.SIGINT); out, err = proc.communicate(timeout=10)
    assert proc.returncode == 130 and "nh " not in events.read_text() and "Switch complete" not in err, (proc.returncode, out, err)
finally:
    if proc.poll() is None: proc.kill(); proc.wait()

def terminal_case(cancel):
    events.unlink(missing_ok=True); pathlib.Path("result").unlink(missing_ok=True)
    pid, fd = pty.fork()
    if pid == 0:
        os.environ.update(TERM="xterm", BUILD_DELAY="2.5")
        os.execvp("bash", ["bash", "modules/ops/system/os.sh", "switch", "iets"])
    status, chunks, start, changed, expanded = None, [], time.monotonic(), None, False
    resize = lambda r, c: fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", r, c, 0, 0))
    def drain(t):
        while select.select([fd], [], [], t)[0]:
            try:
                if not (d := os.read(fd, 65536)): break
                chunks.append(d)
            except OSError as e:
                if e.errno != errno.EIO: raise
                break
            if t: break
    try:
        resize(30, 100)
        while time.monotonic() - start < 10:
            drain(0.05)
            if changed is None and events.exists():
                changed = time.monotonic(); os.write(fd, b"\x03") if cancel else resize(8, 30)
            if not cancel and changed and not expanded and time.monotonic() - changed > 0.6:
                resize(30, 100); expanded = True
            if (res := os.waitpid(pid, os.WNOHANG))[0]:
                status = os.waitstatus_to_exitcode(res[1]); drain(0); break
        output = b"".join(chunks).decode(errors="replace")
        assert changed is not None and status is not None, (status, output)
        if cancel: assert status == 130 and "nh " not in events.read_text() and "Switch complete" not in output, (status, output)
        else: assert expanded and status == 0 and "Switch complete" in output and events.read_text().splitlines() == ["iets", "valid", "nh switch"], (status, output)
    finally:
        os.close(fd)
        if status is None:
            try: os.killpg(pid, signal.SIGKILL)
            except ProcessLookupError: pass
            os.waitpid(pid, 0)

terminal_case(False); terminal_case(True)
print("PTY resize and terminal Ctrl-C contracts passed")
TERMINAL
echo 'NixOS lifecycle adapter tests passed'
