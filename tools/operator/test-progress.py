"""Verify the visible terminal, not the presence of strings in an ANSI stream."""
import errno
import fcntl
import json
import os
import pathlib
import pty
import select
import shutil
import struct
import tempfile
import subprocess
import sys
import termios
import time

from progress import Journal, ProjectionBuffer, Transcript, message, native_record, progress_key, routine
from telemetry import NixHttpObservation, Observation, RemoteTelemetry, cpu_counters, decode, delta
import io


def test_diagnostics():
    fetch = "iets: input 'nixpkgs' is not in the store (/nix/store/" + "a" * 32 + "-source), fetching it"
    record = lambda text: b"@nix " + json.dumps({"action": "msg", "msg": text}).encode()
    assert routine(message(record(fetch)))
    assert routine(message(fetch.encode()))
    assert not routine(message(record("warning: native warning")))
    assert not routine(message(record("trace: arbitrary diagnostic")))
    assert message(b"@nix invalid") == "@nix invalid"
    print("Diagnostic admission tests passed")


def test_projection_conflation():
    def event(action, ident, kind=None, **kwargs):
        return b"@nix " + json.dumps(dict(action=action, id=ident, type=kind, **kwargs)).encode() + b"\n"

    def snapshot(ident, done):
        return event("result", ident, 105, fields=[done, 2_000_000, 0, 0])

    queue = ProjectionBuffer()
    structural = event("start", 7, 100, parent=0, text="copying")
    queue.offer(structural, None)
    # The reported cold build contained 1.12 million progress records.
    # A paused consumer must not turn this burst into 100 MiB of pending data.
    for done in range(1_120_540):
        data = snapshot(7, done)
        queue.offer(data, progress_key(native_record(data)))
    assert queue.size() < 512, queue.size()
    assert queue.metrics()["conflated_records"] == 1_120_539
    assert queue.metrics()["peak_pending_bytes"] < 512
    final = snapshot(7, 1_120_539)
    stop = event("stop", 7)
    queue.offer(stop, None)
    # An identifier reused across a lifecycle barrier cannot erase history.
    queue.offer(structural, None)
    queue.offer(snapshot(7, 1), 7)
    queue.offer(snapshot(8, 2), 8)
    queue.offer(snapshot(7, 3), 7)
    diagnostic = event("msg", 0, msg="warning: preserve me")
    queue.offer(diagnostic, None)
    invalid = event("result", 7, 105, fields=[True, 10, 0, 0])
    assert progress_key(native_record(invalid)) is None
    queue.offer(invalid, None)
    assert queue.pending == (structural + final + stop + structural
                             + snapshot(8, 2) + snapshot(7, 3) + diagnostic + invalid)
    # A blocked write cannot reorder NDJSON or consume unsent data.
    read, write = os.pipe()
    try:
        os.set_blocking(write, False)
        filler = b"x" * 4096
        while True:
            try:
                os.write(write, filler)
            except BlockingIOError:
                break
        expected = bytes(queue.pending)
        queue.pump(write)
        assert bytes(queue.pending) == expected
        os.set_blocking(read, False)
        while True:
            try:
                os.read(read, 65536)
            except BlockingIOError:
                break
        queue.pump(write)
        assert not queue and os.read(read, len(expected)) == expected
    finally:
        os.close(read)
        os.close(write)
    print("Projection: 1,120,540 cumulative updates bounded, structural barriers and backpressure preserved")


def test_footer_attachment_lifecycle():
    from unittest.mock import patch
    with tempfile.TemporaryDirectory() as tmp:
        with patch.dict(os.environ, {"XDG_STATE_HOME": tmp}):
            journal = Journal()
        view = Transcript(io.StringIO(), "build", journal)
        view.tty = True
        view.event("init", "evaluation,remote,import,root", "fixture · build · nix")
        view.event("start", "evaluation", "")
        view.event("done", "evaluation", "")
        view.event("start", "remote", "remote")
        # The graph can begin before the optional sampler is admitted.
        view.rom = "fixture-rom"
        with patch("progress.Monitor") as monitor, patch("progress.RemoteTelemetry", side_effect=OSError("sampler unavailable")):
            view.start_monitor()
            assert monitor.call_args.args[-1] == view.status_path
            first = view.monitor
            view.event("telemetry", "remote", "fixture@neko7 /root/.ssh/key")
            assert view.monitor is first and not view.monitor_failed
            view.native(b'@nix {"action":"result","id":1,"type":105,"fields":[1,2,0,0]}\n')
            first.offer.assert_called_once_with(
                b'@nix {"action":"result","id":1,"type":105,"fields":[1,2,0,0]}\n', 1
            )
            assert view.telemetry is None
            view.event("done", "remote", "verified")
            view.event("start", "import", "import")
            view.start_monitor()
            assert monitor.call_count == 2 and monitor.call_args.args[-1] is None
            view.event("done", "import", "verified")
        journal.close()
    print("Footer attachment: sampler failure preserves the active graph; import gets a fresh footer-free epoch")



def test_host_telemetry():
    def row(seconds, rx, tx, busy, total, **overrides):
        return {"version": 1, "interface": "ens18", "monotonic_ns": seconds * 10**9,
                "rx_bytes": rx, "tx_bytes": tx, "cpu_busy": busy,
                "cpu_total": total, **overrides}

    def reject(record):
        try:
            decode(json.dumps(record))
        except ValueError:
            return
        raise AssertionError(f"Accepted malformed telemetry: {record}")

    # user/nice already include guest. Exclude idle, iowait, and steal.
    assert cpu_counters("cpu 100 20 30 500 50 10 40 25 100 20") == (200, 775)
    first = decode(json.dumps(row(1, 10, 20, 100, 200)))
    second = decode(json.dumps(row(2, 62500010, 1000020, 140, 300)))
    obs = Observation("neko7")
    started = obs.started
    assert "measuring" in obs.live(started)
    assert "unavailable" in obs.live(started + 5)
    obs.ingest(first, started)
    from unittest.mock import patch
    with patch("telemetry.shutil.which", return_value=None):
        telemetry = RemoteTelemetry("nixbuilder@neko7", "/root/.ssh/neko7-nixbuilder")
    try:
        telemetry.observation = obs
        telemetry.disconnected = False
        first_report = telemetry.report(started, False)
        assert first_report["host_partial"] and "unavailable" in first_report["host_summary"]
        obs.ingest(second, started + 1)
        assert not telemetry.report(started + 1, False)["host_partial"]
        assert telemetry.report(started + 6, False)["host_partial"]
        interrupted = telemetry.report(started + 1, True)
        assert interrupted["host_partial"] and interrupted["nix_http_partial"]
    finally:
        telemetry.close()
    assert obs.rates == (500.0, 8.0, 40.0)
    assert "RX 500 Mbps" in obs.live(started + 1)
    assert "CPU 40%" in obs.live(started + 1)
    assert "total 59.6 MiB" in obs.live(started + 1)
    assert "RX 59.6 MiB observed over 1.0s" in obs.summary(started + 1)
    assert "unavailable" in obs.live(started + 6)
    assert "partial observation" in obs.summary(started + 6)
    assert "unavailable" in obs.live(started + 1, disconnected=True)
    late = Observation("neko7")
    late.ingest(first, started)
    late.ingest(second, started + 8)
    assert "unavailable" in late.live(started + 8)
    obs.ingest(row(3, 1, 1000030, 160, 400), started + 2)
    assert obs.invalid and "partial observation" in obs.summary(started + 2)
    for bad in (row(1, -1, 0, 0, 1), row(1, True, 0, 0, 1),
                row(1, 0, 0, 2, 1), row(1, 0, 0, 0, 1, version=2),
                row(1, 0, 0, 0, 1, interface="ens18\\x1b")):
        reject(bad)
    try:
        delta(first, row(2, 30, 30, 120, 220, interface="eth0"))
    except ValueError:
        pass
    else:
        raise AssertionError("accepted changed interface")
    print("Host telemetry rates, CPU, cumulative bytes, stale/reset contracts passed")


def test_nix_http_attribution():
    def record(action, ident, kind=None, **kwargs):
        return b"@nix " + json.dumps(
            {"action": action, "id": ident, "type": kind, **kwargs}).encode()

    def start(ident, url, verb="downloading", kind=101):
        return record("start", ident, kind, text=f"{verb} '{url}'", fields=[url])

    def progress(ident, done, kind=105):
        return record("result", ident, kind, fields=[done, 100000000, 0, 0])

    obs = NixHttpObservation(10)
    assert "no progress observed" in obs.live(10)
    for e in (start(1, "https://cache.example/nar/a"),
              start(2, "http://cache.example/nar/b"),
              start(3, "https://cache.example/nar/c", "uploading"),
              start(4, "file:///tmp/cache"),
              start(5, "https://cache.example/nar/d", kind=100),
              progress(1, 12500000), progress(1, 12500000),
              progress(2, 25000000), progress(3, 99999999),
              progress(4, 99999999), progress(5, 99999999),
              progress(1, 99999999, kind=101), progress(99, 99999999)):
        obs.ingest(e)
    assert obs.total == 37500000
    assert "300 Mbps" in obs.live(11)
    assert "35.8 MiB" in obs.live(11)
    obs.ingest(progress(1, 1))  # Retry/reset: never double count.
    assert obs.partial and obs.total == 37500000
    assert ">=35.8 MiB" in obs.live(12)
    assert "0 Mbps" in obs.live(12)
    obs.ingest(progress(1, 20000000))
    obs.ingest(record("stop", 1))
    obs.ingest(record("stop", 2))
    obs.ingest(progress(1, 99999999))
    assert obs.total == 45000000
    assert "partial observation" in obs.summary(13)
    assert "42.9 MiB" in obs.summary(13)
    print("Nix HTTP activity accounting, duplicate/retry and exclusion tests passed")


def test_switch_events():
    from switch_profile import report

    for events, valid in [
        ("init local,activation;start local;done local;start activation;done activation", True),
        ("init local,activation;start local;pause local;resume local;done local;start activation;done activation", False),
        ("init root,activation;start root;done root;start activation;done activation", False),
    ]:
        view = Transcript(io.StringIO(), "switch")
        lines = []
        accepted = True
        for i, event in enumerate(events.split(";")):
            verb, key = event.split()
            lines.append(f"0.{i}\t{verb}\t{key}\t1 2 3 4 5 6 7 8\t- - -")
            if accepted:
                try:
                    view.event(verb, key, "fixture · switch · nix")
                except ValueError:
                    accepted = False
        assert accepted == valid, events
        assert report(lines, 0, 1000, 0, "nix")["complete"] == valid, events


def test_phase_contract():
    transcript = Transcript(io.StringIO(), "switch")
    def reject(verb, phase, detail="fixture"):
        try:
            transcript.event(verb, phase, detail)
        except ValueError:
            return
        raise AssertionError(f"Accepted invalid {verb} {phase}")
    reject("start", "local")
    reject("init", "local")
    transcript.event("init", "evaluation,remote,import,root,activation", "fixture · switch · nix")
    reject("init", "local,activation")
    reject("start", "activation")
    reject("telemetry", "remote")
    reject("skip", "evaluation")
    transcript.event("start", "evaluation", "evaluate")
    reject("done", "remote")
    reject("detail", "evaluation")
    transcript.event("done", "evaluation", "registered")
    for phase in ("remote", "import"):
        transcript.event("start", phase, "work")
        transcript.event("pause", phase, "authenticate")
        reject("start", "activation")
        reject("pause", phase)
        reject("done", phase)
        reject("telemetry", phase)
        transcript.event("resume", phase, "authorised")
        if phase == "remote":
            transcript.event("telemetry", phase, "nixbuilder@neko7 /root/.ssh/neko7-nixbuilder")
            reject("telemetry", phase)
        else:
            reject("telemetry", phase)
        reject("resume", phase)
        transcript.event("done", phase, "complete")
        reject("start", phase)
    reject("skip", "root")
    transcript.event("start", "root", "publish")
    transcript.event("done", "root", "verified")
    transcript.event("start", "activation", "activate")
    transcript.event("done", "activation", "done")
    reject("start", "activation")
    assert transcript.monitor is None  # No native activity, no ROM process.
    print("Ordered phase and authentication contracts passed")


def test_rejected_protocol_never_acknowledges_activation():
    # Exercise the actual socket protocol rather than only the in-memory
    # state projection. A failed admission must never execute the next stage.
    with tempfile.TemporaryDirectory() as tmp:
        script = pathlib.Path(tmp) / "adapter.sh"
        marker = pathlib.Path(tmp) / "activated"
        script.write_text(
            'set -euo pipefail\n'
            f'source "{pathlib.Path(__file__).with_name("phase.sh").resolve()}"\n'
            'phase_event init local,activation "fixture · switch · nix"\n'
            'phase_event start activation "invalid transition"\n'
            f'touch "{marker}"\n'
        )
        result = subprocess.run(
            [sys.executable, str(pathlib.Path(__file__).with_name("progress.py")),
             str(script), "switch"],
            stdout=subprocess.PIPE, stderr=subprocess.PIPE, timeout=10,
        )
        assert result.returncode != 0 and not marker.exists(), result
        assert b"phase protocol rejected" in result.stderr, result.stderr
        assert b"Switch complete" not in result.stderr, result.stderr
    print("Invalid phase admission rejected by actual adapter channel")


def test_rom_contract():
    # Nix uses nested Substitute and CopyPath activities for a single path.
    # This trace reproduces the real SSH-NG loopback failure independently
    # of the transfer scheduler and the availability of a remote machine.
    path = "/nix/store/" + "a" * 32 + "-fixture"
    peer = "ssh-ng://localhost"
    events = [
        {"action": "msg", "level": 3, "msg": "this path will be fetched:"},
        {"action": "msg", "level": 3, "msg": "  " + path},
        {"action": "msg", "level": 1, "msg": "warning: fixture warning"},
        {"action": "start", "level": 3, "id": 1, "parent": 0,
         "text": "substituting", "type": 108, "fields": [path, peer]},
        {"action": "start", "level": 3, "id": 2, "parent": 1,
         "text": "copying", "type": 100, "fields": [path, peer, "local://"]},
        {"action": "stop", "id": 2},
        {"action": "stop", "id": 1},
    ]
    data = b"".join(b"@nix " + json.dumps(e).encode() + b"\n" for e in events)
    result = subprocess.run(
        ["nixfiles-rom", "--platform", "nix", "--legend", "compact", "--summary", "concise"],
        input=data, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
        env=dict(os.environ, TERM="dumb"), timeout=15,
    )
    text = result.stdout.decode(errors="replace")
    assert result.returncode == 0, text
    assert "unfinished activities" not in text and "Finished after" in text, text
    assert "warning: fixture warning" in text, text
    print("ROM transfer identity and diagnostic contract passed")


def screen_for(data, width=100, height=30):
    import pyte
    screen = pyte.Screen(width, height)
    pyte.ByteStream(screen).feed(data)
    return screen


def visible(screen):
    return "\n".join(line.rstrip() for line in screen.display)


def assert_transcript(screen, success):
    text = visible(screen)
    assert "Pending" not in text and "Local GC root" not in text, text
    assert "@nix " not in text and "is not in the store" not in text, text
    assert "Building NixOS configuration" not in text, text
    assert "Starting [systemd-run]" not in text, text
    assert not screen.cursor.hidden, text
    if success:
        assert "unfinished activities" not in text and "Monitor ended abnormally" not in text, text
        assert text.count("Switch complete") == 1, text
        assert text.count("Activating configuration") == 1, text
    else:
        assert "Switch complete" not in text, text
    return text


def verify_screens(hit_path, cold_path, fail_path):
    hit = assert_transcript(screen_for(pathlib.Path(hit_path).read_bytes()), True)
    assert "evaluation " in hit and "activation " in hit and "remote " not in hit, hit
    assert hit.count("System closure already available") == 1, hit
    assert hit.count("No package changes (same system closure)") == 1, hit
    assert "PATHS:" not in hit and "Importing system closure" not in hit, hit
    cold = assert_transcript(screen_for(pathlib.Path(cold_path).read_bytes()), True)
    assert all(f"{key} " in cold for key in ("evaluation", "remote", "auth", "import", "activation")), cold
    assert cold.count("Building on neko7") == 1, cold
    assert cold.count("Importing system closure") == 1, cold
    assert cold.count("Authentication required") == 2, cold
    assert "RX 59.6 MiB observed over 1.0s" in cold, cold
    assert "Nix HTTP (remote phase) | 29.8 MiB observed" in cold, cold
    assert "neko7 host" not in hit and "Nix HTTP" not in hit, hit
    fail = assert_transcript(screen_for(pathlib.Path(fail_path).read_bytes()), False)
    assert "Switch failed (exit 70," in fail and "Activating configuration" not in fail, fail
    print("Terminal cell verification: cold, local hit, failure")


def exercise(mode):
    """Use the real terminal renderer in a PTY; drive resize/Ctrl+C externally."""
    import pyte
    screen = pyte.Screen(100, 30)
    stream = pyte.ByteStream(screen)
    pid, fd = pty.fork()
    if pid == 0:
        fcntl.ioctl(2, termios.TIOCSWINSZ, struct.pack("HHHH", 30, 100, 0, 0))
        os.environ["TERM"] = "xterm"
        os.execvp("just", ["just", "switch"])
    data = bytearray()
    acted = False
    deadline = time.monotonic() + 20
    try:
        while time.monotonic() < deadline:
            ready, _, _ = select.select([fd], [], [], 0.1)
            if not ready:
                continue
            try:
                chunk = os.read(fd, 65536)
            except OSError as error:
                if error.errno == errno.EIO:
                    break
                raise
            if not chunk:
                break
            data.extend(chunk)
            stream.feed(chunk)
            if not acted and "ffmpeg" in visible(screen):
                acted = True
                if mode == "interrupt":
                    os.write(fd, b"\x03")
                else:
                    screen.resize(lines=20, columns=65)
                    fcntl.ioctl(fd, termios.TIOCSWINSZ, struct.pack("HHHH", 20, 65, 0, 0))
        else:
            raise RuntimeError("terminal scenario timed out")
        _, status = os.waitpid(pid, 0)
        assert acted, "ROM never rendered the running derivation"
        assert not screen.cursor.hidden, visible(screen)
        if mode == "interrupt":
            assert os.waitstatus_to_exitcode(status) != 0, visible(screen)
            assert b"Activating configuration" not in data, visible(screen)
            assert b"Switch complete" not in data, visible(screen)
        else:
            assert os.waitstatus_to_exitcode(status) == 0, visible(screen)
            assert_transcript(screen, True)
        print(f"Real PTY {mode}: passed")
    finally:
        os.close(fd)


def test_rom_footer(onlcr=True):
    """Inspect live terminal cells after log bursts, graph changes and resize."""
    import pyte

    with tempfile.TemporaryDirectory() as tmp:
        status = pathlib.Path(tmp) / "status"
        screen = pyte.Screen(100, 30)
        stream = pyte.ByteStream(screen)
        nix = "Nix HTTP(obs) 312 Mbps / 2.10 GiB"
        host = "neko7 host RX 511 Mbps CPU 38% total 3.42 GiB TX 8 Mbps"

        def publish():
            pending = status.with_suffix(".tmp")
            pending.write_text(nix + " | " + host + "\n", encoding="ascii")
            os.replace(pending, status)

        publish()
        master, slave = pty.openpty()
        attrs = termios.tcgetattr(slave)
        if onlcr:
            attrs[1] |= termios.OPOST | termios.ONLCR
        else:
            attrs[1] &= ~termios.ONLCR
        termios.tcsetattr(slave, termios.TCSANOW, attrs)
        fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 30, 100, 0, 0))
        proc = subprocess.Popen(
            ["nixfiles-rom", "--platform", "nix", "--legend", "compact", "--summary", "concise"],
            stdin=subprocess.PIPE, stdout=slave, stderr=slave,
            env=dict(os.environ, TERM="xterm", NIXFILES_ROM_TELEMETRY_FILE=str(status)),
        )
        os.close(slave)

        def send(events):
            proc.stdin.write(b"".join(b"@nix " + json.dumps(event).encode() + b"\n" for event in events))
            proc.stdin.flush()

        def read():
            ready, _, _ = select.select([master], [], [], 0.1)
            if not ready:
                return
            try:
                chunk = os.read(master, 65536)
            except OSError as error:
                if error.errno == errno.EIO:
                    return
                raise
            stream.feed(chunk)

        def wait_for(predicate, label):
            deadline = time.monotonic() + 8
            while time.monotonic() < deadline:
                read()
                if predicate():
                    return
                if proc.poll() is not None:
                    break
            raise AssertionError(f"{label}: {visible(screen)}")

        def footer(marker=None):
            rows = [line.rstrip() for line in screen.display]
            # The cursor is on the final rendered row, not scrollback.
            # ROM reserves the terminal's last column and clips narrow rows.
            expected = (nix + " | " + host)[:screen.columns - 1].rstrip()
            y = screen.cursor.y
            return (rows[y] == expected
                    and sum(line.startswith("Nix HTTP(obs)") for line in rows) == 1
                    and (marker is None or any(marker in line for line in rows[:y])))

        try:
            wait_for(footer, "initial footer")
            send([
                {"action": "start", "level": 3, "id": i, "parent": 0,
                 "text": "building footer-fixture", "type": 105,
                 "fields": ["/nix/store/" + "a"*32 + f"-footer-fixture-{i}.drv", "neko7", 1, 1]}
                for i in range(1, 13)
            ])
            wait_for(lambda: footer("footer-fixture"), "expanded graph footer")
            send([{"action": "msg", "level": 1, "msg": f"warning: footer-log-{i:02d}"}
                  for i in range(40)])
            wait_for(lambda: footer("footer-log-39"), "footer after log burst")
            nix = "Nix HTTP(obs) 420 Mbps / 2.80 GiB"
            host = "neko7 host RX 498 Mbps CPU 52% total 4.12 GiB TX 4 Mbps"
            publish()
            wait_for(footer, "updated footer")
            os.utime(status, (time.time()-10, time.time()-10))
            wait_for(lambda: "Telemetry unavailable (stale snapshot)" in visible(screen)
                     and nix not in visible(screen), "independent expiry")
            publish()
            wait_for(footer, "fresh snapshot after expiry")
            screen.resize(lines=20, columns=65)
            fcntl.ioctl(master, termios.TIOCSWINSZ, struct.pack("HHHH", 20, 65, 0, 0))
            nix = "Nix HTTP(obs) 390 Mbps / 3.10 GiB"
            publish()
            wait_for(footer, "first narrow frame")
            send([{"action": "msg", "level": 1, "msg": "warning: footer-resized"}])
            wait_for(lambda: footer("footer-resized"), "resized footer")
            send([{"action": "stop", "id": i} for i in range(1, 13)])
            send([{"action": "msg", "level": 1, "msg": "warning: footer-shrunk"}])
            wait_for(lambda: footer("footer-shrunk"), "contracted graph footer")
            proc.stdin.close()
            deadline = time.monotonic() + 8
            while proc.poll() is None and time.monotonic() < deadline:
                read()
            assert proc.wait(timeout=2) == 0, visible(screen)
            read()
            assert "Finished" in visible(screen), visible(screen)
            assert "Nix HTTP(obs)" not in visible(screen) and "neko7 host RX" not in visible(screen), visible(screen)
            assert not screen.cursor.hidden, visible(screen)
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait()
            os.close(master)
    print(f"ROM live footer (ONLCR={onlcr}): graph growth/shrink, log burst, refresh, resize and final frame passed")


def test_rom_log_origin():
    """The live log cursor is independent of the tty's LF translation."""
    import pyte
    master, slave = pty.openpty()
    attrs = termios.tcgetattr(slave)
    attrs[1] &= ~termios.ONLCR
    termios.tcsetattr(slave, termios.TCSANOW, attrs)
    fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 30, 120, 0, 0))
    proc = subprocess.Popen(
        ["nixfiles-rom", "--platform", "nix", "--legend", "compact", "--summary", "concise"],
        stdin=subprocess.PIPE, stdout=slave, stderr=slave, env=dict(os.environ, TERM="xterm"),
    )
    os.close(slave)
    screen = pyte.Screen(120, 30)
    stream = pyte.ByteStream(screen)
    messages = [
        "these 18 paths will be fetched (20.1 MiB download, 20.1 MiB unpacked):",
        "  /nix/store/" + "a" * 32 + "-first-fixture",
        "  /nix/store/" + "b" * 32 + "-second-fixture",
    ]
    try:
        for text in messages:
            proc.stdin.write(b"@nix " + json.dumps(dict(action="msg", level=1, msg=text)).encode() + b"\n")
        proc.stdin.flush()
        deadline = time.monotonic() + 5
        while time.monotonic() < deadline:
            if select.select([master], [], [], .1)[0]:
                stream.feed(os.read(master, 65536))
            if all(text in [line.rstrip() for line in screen.display] for text in messages):
                break
        else:
            raise AssertionError("structured log rows drift with ONLCR disabled: " + visible(screen))
    finally:
        proc.kill()
        proc.wait()
        os.close(master)
    print("ROM structured logs retain column origins with ONLCR disabled")



def test_native_outcome():
    diagnostic = b'@nix {"action":"msg","level":0,"msg":"error: fixture preflight diagnostic"}\n'
    with tempfile.TemporaryDirectory() as tmp:
        outcome = pathlib.Path(tmp) / "outcome"
        for value, expected in (("verified", "Finished after"), ("stopped", "Observation ended after")):
            outcome.write_text(value + "\n")
            result = subprocess.run(
                ["nixfiles-rom", "--platform", "nix", "--legend", "compact", "--summary", "concise"],
                input=diagnostic, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                env=dict(os.environ, TERM="dumb", NIXFILES_ROM_OUTCOME_FILE=str(outcome)),
                timeout=10,
            )
            text = result.stdout.decode(errors="replace")
            assert result.returncode == 0 and expected in text, text
            assert "fixture preflight diagnostic" in text, text
            assert "Exited with" not in text and "Error: Build failed" not in text, text
    print("Managed ROM result follows native verified completion, not diagnostic severity")


def test_observer_isolation():
    """A frozen renderer cannot stall a producer or a fresh remote sample."""
    with tempfile.TemporaryDirectory() as tmp:
        directory = pathlib.Path(tmp)
        bin_dir = directory / "bin"
        bin_dir.mkdir()
        marker = directory / "producer-done"
        path_file = directory / "status-path"
        state = directory / "state"
        bash = shutil.which("bash")
        def executable(name, body):
            path = bin_dir / name
            path.write_text(f"#!{bash}\n" + body)
            path.chmod(0o700)

        # Never read stdin. The previous synchronous pipe cannot finish even
        # a fraction of the producer below while this child is alive.
        executable("nixfiles-rom", 'if [[ -n ${NIXFILES_ROM_TELEMETRY_FILE:-} ]]; then\n'
                   'printf "%s" "$NIXFILES_ROM_TELEMETRY_FILE" > "$STATUS_PATH"\nexec sleep 30\n'
                   'else\ncat >/dev/null\nprintf "fresh import projection\\r\\n" >&2\nfi\n')
        executable("ssh", "exit 99\n")
        executable("sudo", 'exec "$PYTHON" "$COUNTERS"\n')
        counters = directory / "counters.py"
        counters.write_text(
            "import json,time\n"
            "n=0\n"
            "while True:\n"
            " print(json.dumps(dict(version=1,interface='ens18',monotonic_ns=time.monotonic_ns(),"
            "rx_bytes=n*1000000,tx_bytes=n*10000,cpu_busy=n*4,cpu_total=n*10)),flush=True)\n"
            " n+=1; time.sleep(.1)\n"
        )
        producer = directory / "producer.py"
        # Real regular-file writes: large enough to exceed every pipe and the
        # bounded renderer queue. Native operation continues after the burst.
        line = b'@nix {"action":"msg","level":3,"msg":"' + b"x"*2048 + b'"}\n'
        records = 4096
        producer.write_text(
            "import os,time,pathlib\n"
            f"line={line!r}\n"
            f"for _ in range({records}): os.write(2,line)\n"
            "pathlib.Path(os.environ['PRODUCER_DONE']).write_text('done')\n"
            "time.sleep(2.5)\n"
        )
        adapter = directory / "adapter.sh"
        adapter.write_text(
            'set -euo pipefail\n'
            f'source "{pathlib.Path(__file__).with_name("phase.sh").resolve()}"\n'
            'phase_event init evaluation,remote,import,root "fixture · build · nix"\n'
            'phase_event start evaluation\nphase_event done evaluation\n'
            'phase_event peer "" neko7\n'
            'phase_event start remote fixture\n'
            'phase_event telemetry remote "nixbuilder@neko7 /root/.ssh/neko7-nixbuilder"\n'
            '"$PYTHON" "$PRODUCER"\n'
            'phase_event done remote verified\n'
            'phase_event start import fixture\n'
            'echo import-fixture >&2\n'
            'phase_event done import verified\n'
            'phase_event start root\nphase_event done root\n'
        )
        env = dict(os.environ, TERM="xterm", PATH=str(bin_dir)+os.pathsep+os.environ["PATH"],
                   XDG_STATE_HOME=str(state), STATUS_PATH=str(path_file), PYTHON=sys.executable,
                   NIXFILES_PROFILE_EVENTS=str(directory / "profile-events"),
                   COUNTERS=str(counters), PRODUCER=str(producer), PRODUCER_DONE=str(marker))
        master, slave = pty.openpty()
        fcntl.ioctl(slave, termios.TIOCSWINSZ, struct.pack("HHHH", 30, 100, 0, 0))
        proc = subprocess.Popen(
            [sys.executable, str(pathlib.Path(__file__).with_name("progress.py")), str(adapter), "build"],
            env=env, stdout=subprocess.PIPE, stderr=slave,
        )
        os.close(slave)
        captured = bytearray()
        snapshots = set()
        started = time.monotonic()
        producer_elapsed = None
        try:
            while time.monotonic()-started < 10:
                if marker.exists() and producer_elapsed is None:
                    producer_elapsed = time.monotonic()-started
                if path_file.exists():
                    try:
                        text = pathlib.Path(path_file.read_text()).read_text()
                        if "CPU 40%" in text:
                            snapshots.add(text)
                    except (OSError, ValueError):
                        pass
                ready, _, _ = select.select([master], [], [], .025)
                if ready:
                    try:
                        chunk = os.read(master, 65536)
                    except OSError as error:
                        if error.errno == errno.EIO:
                            break
                        raise
                    captured.extend(chunk)
                if proc.poll() is not None and not ready:
                    break
            assert proc.wait(timeout=1) == 0, captured.decode(errors="replace")
            assert producer_elapsed is not None and producer_elapsed < 3, producer_elapsed
            assert len(snapshots) >= 3, snapshots
            logs = list(state.glob("nixfiles/operator/operation-*/native.log"))
            assert len(logs) == 1 and logs[0].stat().st_size == len(line)*records + len(b"import-fixture\n"), logs
            assert logs[0].read_bytes() == line*records + b"import-fixture\n"
            assert b"Build complete" in captured and b"Live monitor retired" in captured, captured
            assert b"fresh import projection" in captured, captured
            rows = json.loads((directory / "projection-observation.json").read_text())
            assert [(r["phase"], r["state"]) for r in rows] == [("remote", "retired"), ("import", "finished")], rows
            assert rows[0]["reason"] == "ROM structural event backlog", rows
            assert rows[0]["peak_pending_bytes"] <= 1024 * 1024, rows
            print(f"Frozen ROM: {records} native records, {len(line)*records} bytes in "
                  f"{producer_elapsed:.3f}s; {len(snapshots)} distinct host snapshots; exact journal retained")
        finally:
            if proc.poll() is None:
                proc.kill()
                proc.wait()
            os.close(master)


def replay(path):
    # Exercise ROM itself on native events from the isolated Nix stores.
    with open(path, "rb") as log:
        result = subprocess.run(["nixfiles-rom", "--platform", "nix", "--legend", "compact",
                                 "--summary", "concise"], stdin=log,
                                stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                env=dict(os.environ, TERM="dumb"))
    text = result.stdout.decode(errors="replace")
    assert result.returncode == 0, text
    assert "@nix " not in text and "Finished after" in text, text
    assert "unfinished activities" not in text, text
    print("Native Nix event replay through ROM passed")


if __name__ == "__main__":
    if len(sys.argv) == 1:
        test_diagnostics()
        test_projection_conflation()
        test_footer_attachment_lifecycle()
        test_host_telemetry()
        test_nix_http_attribution()
        test_switch_events()
        test_phase_contract()
        test_rejected_protocol_never_acknowledges_activation()
        test_rom_contract()
        test_rom_footer()
        test_rom_footer(onlcr=False)
        test_rom_log_origin()
        test_native_outcome()
        test_observer_isolation()
    else:
        if sys.argv[1] == "--screen":
            verify_screens(*sys.argv[2:])
        elif sys.argv[1] == "--exercise":
            exercise(sys.argv[2])
        else:
            replay(sys.argv[1])
