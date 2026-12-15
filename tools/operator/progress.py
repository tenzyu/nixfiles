"""Route lifecycle events to ROM and NH; never draw a terminal frame."""
import collections
import json
import os
import re
import selectors
import shutil
import signal
import socket
import subprocess
import sys
import tempfile
import time
from pathlib import Path

from telemetry import RemoteTelemetry, STALE_SECONDS

ROUTINE = (
    re.compile(r"iets: input '[^'\n]+' is not in the store \(/nix/store/[^)\n]+\), fetching it"),
    re.compile(r"trace: (?:LazyVim/LazyVim|folke/lazy\.nvim): Using source \([^()\n]+\)"),
    re.compile(r"re-evaluating: [^\n]+"),
)
HEADINGS = {
    "evaluation": "Evaluating configuration",
    "remote": "Building on",
    "import": "Importing system closure",
    "local": "Building configuration",
}
PHASES = {*HEADINGS, "root", "activation"}


def message(line):
    """Decode only diagnostic messages; activity records belong to ROM."""
    if not line.startswith(b"@nix "):
        return line.decode(errors="replace").rstrip("\r\n")
    try:
        event = json.loads(line[5:])
    except ValueError:
        return line.decode(errors="replace").rstrip("\r\n")
    if not isinstance(event, dict):
        return line.decode(errors="replace").rstrip("\r\n")
    if event.get("action") == "msg" and isinstance(event.get("msg"), str):
        return event["msg"]
    if event.get("action") == "result" and event.get("type") == 101:
        fields = event.get("fields", [])
        if isinstance(fields, list) and fields and isinstance(fields[0], str):
            return fields[0]
    if event.get("action") in ("start", "stop", "result"):
        return None
    return line.decode(errors="replace").rstrip("\r\n")


def routine(text):
    return text is not None and any(pattern.fullmatch(text) for pattern in ROUTINE)


# Native commands append to a regular file, never to a pipe drained by the UI.
# Bounded reader work and bounded monitor buffering are independent contracts.
READ_BYTES = 64 * 1024
MAX_RECORD = READ_BYTES
MONITOR_CAPACITY = 1024 * 1024
POLL_INTERVAL = 0.025
HANDOFF_SECONDS = 2.0


class Journal:
    def __init__(self):
        root = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "nixfiles/operator"
        root.mkdir(mode=0o700, parents=True, exist_ok=True)
        self.directory = Path(tempfile.mkdtemp(prefix="operation-", dir=root))
        self.path = self.directory / "native.log"
        self.writer = self.path.open("ab", buffering=0)
        self.reader = self.path.open("rb", buffering=0)
        self.partial = b""
        self.discarding = False
        self.retain = False

    def batch(self, view):
        data = self.reader.read(READ_BYTES)
        if not data:
            return False
        if self.discarding:
            _, separator, data = data.partition(b"\n")
            if not separator:
                return True
            self.discarding = False
        records = (self.partial + data).split(b"\n")
        self.partial = records.pop()
        for record in records:
            if len(record) > MAX_RECORD:
                view.incomplete_observation()
            else:
                view.native(record + b"\n")
        if len(self.partial) > MAX_RECORD:
            self.partial = b""
            self.discarding = True
            view.incomplete_observation()
        return True

    def boundary(self, view):
        # The producer is waiting for a phase acknowledgement. Do not replay
        # an unbounded backlog in its critical path, even at handoff.
        deadline = time.monotonic() + 0.25
        while time.monotonic() < deadline:
            if not self.batch(view):
                if self.partial:
                    view.native(self.partial + b"\n")
                self.partial = b""
                self.discarding = False
                return
            view.poll()
        if self.reader.tell() < self.path.stat().st_size or self.partial:
            self.reader.seek(0, os.SEEK_END)
            self.partial = b""
            self.discarding = False
            view.incomplete_observation()

    def close(self):
        self.writer.close()
        self.reader.close()
        if not self.retain:
            self.path.unlink()
            self.directory.rmdir()


class Monitor:
    """Best-effort projection. Overflow retires the entire projection, not events."""
    def __init__(self, executable, stream, directory, telemetry_path):
        self.outcome = directory / "outcome"
        self.outcome.unlink(missing_ok=True)
        env = dict(os.environ, NIXFILES_ROM_OUTCOME_FILE=str(self.outcome))
        env.pop("NIXFILES_ROM_TELEMETRY_FILE", None)
        if telemetry_path is not None:
            env["NIXFILES_ROM_TELEMETRY_FILE"] = str(telemetry_path)
        self.proc = subprocess.Popen(
            [executable, "--platform", "nix", "--legend", "compact", "--summary", "concise"],
            stdin=subprocess.PIPE, stdout=stream, stderr=stream, env=env, bufsize=0,
        )
        os.set_blocking(self.proc.stdin.fileno(), False)
        self.pending = bytearray()

    def offer(self, data):
        if len(self.pending) + len(data) > MONITOR_CAPACITY:
            raise BufferError("ROM fell behind")
        self.pending.extend(data)

    def pump(self):
        if self.proc.poll() is not None:
            raise BrokenPipeError("ROM exited")
        if self.pending:
            try:
                count = os.write(self.proc.stdin.fileno(), self.pending)
            except BlockingIOError:
                return
            del self.pending[:count]

    def finish(self, verified):
        deadline = time.monotonic() + HANDOFF_SECONDS
        try:
            while self.pending:
                self.pump()
                if time.monotonic() >= deadline:
                    return False
                if self.pending:
                    time.sleep(POLL_INTERVAL)
            self.outcome.write_text("verified\n" if verified else "stopped\n", encoding="ascii")
            self.proc.stdin.close()
            return self.proc.wait(timeout=max(0.01, deadline - time.monotonic())) == 0
        except (OSError, subprocess.TimeoutExpired):
            return False
        finally:
            self.cancel()

    def cancel(self):
        if self.proc.poll() is None:
            self.proc.kill()
        self.proc.stdin.close()
        try:
            self.proc.wait(timeout=0.25)
        except subprocess.TimeoutExpired:
            pass
        self.outcome.unlink(missing_ok=True)


class Transcript:
    """One writer at a time: ROM for a native operation, then NH or the prompt."""
    def __init__(self, stream, action, journal=None):
        self.stream = stream
        self.journal = journal
        self.action = action
        self.started = time.monotonic()
        self.phases = {}
        self.current = None
        self.peer = ""
        self.monitor = None
        self.rom = shutil.which("nixfiles-rom")
        self.monitor_failed = False
        self.paused = False
        self.recent = collections.deque(maxlen=12)
        self.tty = stream.isatty() and os.environ.get("TERM") != "dumb"
        self.color = self.tty and "NO_COLOR" not in os.environ
        self.evaluator = ""
        self.telemetry = None
        self.telemetry_requested = False

    def write(self, text):
        self.stream.write(text)
        self.stream.flush()

    def heading(self, text):
        prefix = "\x1b[32m>\x1b[0m" if self.color else ">"
        self.write(f"{prefix} {text}\n")

    def reset_terminal(self):
        if self.tty:
            self.write("\x1b[?2026l\x1b[?25h\x1b[0m")

    def start_monitor(self):
        if self.monitor is not None or self.monitor_failed or not self.tty or self.journal is None:
            return
        try:
            if self.rom is None:
                raise OSError("ROM unavailable")
            self.monitor = Monitor(
                self.rom, self.stream, self.journal.directory,
                self.telemetry.path if self.telemetry is not None else None,
            )
        except OSError:
            self.incomplete_projection()

    def incomplete_projection(self):
        self.monitor_failed = True
        if self.journal is not None:
            self.journal.retain = True
        proc, self.monitor = self.monitor, None
        if proc is not None:
            proc.cancel()
            # ROM no longer owns the terminal. Retire its last visible status
            # without waiting for a stopped terminal or reentering the UI pipe.
            try:
                fd = os.open(f"/proc/self/fd/{self.stream.fileno()}",
                             os.O_WRONLY | os.O_NONBLOCK | os.O_NOCTTY)
                try:
                    os.write(fd, b"\x1b[?2026l\x1b[?25h\x1b[0m\r\x1b[2K"
                             b"Live monitor retired; native operation continues.\n")
                finally:
                    os.close(fd)
            except (OSError, ValueError):
                pass

    def incomplete_observation(self):
        if self.telemetry is not None:
            self.telemetry.nix.partial = True
        self.incomplete_projection()

    def stop_monitor(self, verified=False):
        proc, self.monitor = self.monitor, None
        if proc is not None and not proc.finish(verified):
            self.incomplete_projection()
        if proc is not None or self.monitor_failed:
            self.reset_terminal()
        if self.monitor_failed:
            self.heading("Live monitor retired; native operation remains authoritative")
        self.monitor_failed = False

    def poll(self):
        # Each source gets a turn even while the journal is continuously growing.
        if self.telemetry is not None:
            self.telemetry.poll()
        if self.monitor is not None:
            try:
                self.monitor.pump()
            except OSError:
                self.incomplete_projection()

    def end_remote(self, interrupted=False):
        telemetry, self.telemetry = self.telemetry, None
        if telemetry is None:
            self.stop_monitor(verified=not interrupted)
            return
        telemetry.poll()
        now = time.monotonic()
        summary = telemetry.observation.summary(now, telemetry.disconnected or interrupted)
        nix_summary = telemetry.nix.summary(now, interrupted)
        if os.environ.get("NIXFILES_PROFILE_EVENTS"):
            # Persist the same observations displayed by the existing sidecar.
            # Raw endpoint credentials and native log messages are not collected.
            observation = telemetry.observation
            nix = telemetry.nix
            record = {
                "host": observation.host,
                "host_summary": summary,
                "host_first_sample": observation.first,
                "host_last_sample": observation.last,
                "host_partial": (observation.invalid or telemetry.disconnected or interrupted
                                 or observation.last_seen is None or now - observation.last_seen > STALE_SECONDS),
                "nix_http_summary": nix_summary,
                "nix_http_observed_bytes": nix.total if nix.progress_seen else None,
                "nix_http_partial": bool(nix.partial or interrupted or nix.activities),
            }
            try:
                path = Path(os.environ["NIXFILES_PROFILE_EVENTS"]).with_name("remote-observation.json")
                path.write_text(json.dumps(record) + "\n")
            except OSError:
                self.heading("Remote profile observation unavailable")
        telemetry.stop()
        try:
            self.stop_monitor(verified=not interrupted)
        finally:
            telemetry.close()
        self.heading(summary)
        self.heading(nix_summary)

    def native(self, data):
        if self.telemetry is not None and self.current == "remote" and not self.paused:
            self.telemetry.nix.ingest(data)
        text = message(data)
        if routine(text):
            self.recent.append(text[-4096:])
            return
        if self.current in HEADINGS and not self.paused and data.strip():
            self.start_monitor()
        if self.monitor is not None:
            try:
                self.monitor.offer(data)
            except BufferError:
                self.incomplete_projection()
        # The journal is the diagnostic source of truth. Do not fall back to
        # synchronous terminal writes in the hot path if the renderer fails.
        if text is not None:
            self.recent.append(text[-4096:])
            if self.monitor is None and self.journal is not None:
                self.journal.retain = True

    def event(self, verb, key, detail):
        if verb == "init":
            order = key.split(",")
            if self.phases or not detail or len(set(order)) != len(order) or any(p not in PHASES for p in order):
                raise ValueError("invalid or duplicate operator phase plan")
            if (self.action in ("switch", "boot")) != (order[-1] == "activation"):
                raise ValueError("phase plan conflicts with requested operation")
            host, _, self.evaluator = detail.rpartition(" · ")
            self.phases = dict.fromkeys(order, "pending")
            self.write(host + "\n")
            return
        if not self.phases:
            raise ValueError("event before operator phase plan")
        if verb == "peer":
            self.peer = detail
            return
        if verb == "telemetry":
            if key != "remote" or self.current != key or self.paused or self.telemetry_requested:
                raise ValueError("telemetry outside remote realisation")
            self.telemetry_requested = True
            if self.tty:
                try:
                    self.telemetry = RemoteTelemetry(*detail.split(" ", 1))
                except (OSError, ValueError, TypeError):
                    self.heading("Remote host telemetry unavailable")
                else:
                    self.start_monitor()
            return
        if key not in self.phases:
            raise ValueError(f"unknown lifecycle phase: {key}")
        pending = next((p for p, state in self.phases.items() if state == "pending"), None)
        if verb in ("start", "skip"):
            if self.current is not None or key != pending:
                raise ValueError("out-of-order operator phase")
            if verb == "skip":
                if key not in ("remote", "import"):
                    raise ValueError("required phase cannot be skipped")
                self.phases[key] = "skipped"
                if key == "remote":
                    self.heading("System closure already available")
                return
            self.current = key
            self.phases[key] = "running"
            self.recent.clear()
            if key in ("evaluation", "local"):
                self.heading(f"{HEADINGS[key]} ({self.evaluator})")
            elif key == "remote":
                self.heading(f"{HEADINGS[key]} {self.peer or 'remote builder'}")
            elif key == "import":
                self.heading(HEADINGS[key])
        elif verb == "pause":
            if self.current != key or self.paused or key not in ("remote", "import"):
                raise ValueError("pause outside running authentication boundary")
            self.stop_monitor()
            self.paused = True
            self.heading("Authentication required")
        elif verb == "resume":
            if self.current != key or not self.paused:
                raise ValueError("resume outside paused phase")
            self.paused = False
        elif verb == "done":
            if self.current != key or self.paused:
                raise ValueError("completion outside running phase")
            if key == "remote":
                self.end_remote()
            else:
                self.stop_monitor(verified=True)
            self.phases[key] = "done"
            self.current = None
        else:
            raise ValueError(f"unknown lifecycle event: {verb}")

    def finish(self, status):
        self.end_remote(interrupted=bool(status))
        if status and self.recent:
            self.heading("Recent native diagnostics")
            for text in self.recent:
                self.write(text + "\n")
        if self.journal is not None:
            self.journal.retain |= bool(status)
            if self.journal.retain:
                self.heading(f"Native log: {self.journal.path}")
        elapsed = time.monotonic() - self.started
        if status:
            outcome = "interrupted" if status in (130, 143) else "failed"
            self.write(f"! {self.action.capitalize()} {outcome} (exit {status}, {elapsed:.1f}s)\n")
        else:
            self.heading(f"{self.action.capitalize()} complete ({elapsed:.1f}s)")


def run(script, args):
    journal = Journal()
    view = Transcript(sys.stderr, args[0], journal)
    parent, child = socket.socketpair()
    tty = os.dup(sys.stderr.fileno())
    env = dict(os.environ, NIXFILES_UI_FD=str(child.fileno()), NIXFILES_TTY_FD=str(tty))
    try:
        proc = subprocess.Popen(["bash", script, *args], env=env,
                                pass_fds=(child.fileno(), tty),
                                stdout=subprocess.PIPE, stderr=journal.writer)
    except BaseException:
        journal.close()
        parent.close()
        raise
    finally:
        child.close()
        os.close(tty)
    selector = selectors.DefaultSelector()
    selector.register(parent, selectors.EVENT_READ, "control")
    selector.register(proc.stdout, selectors.EVENT_READ, "stdout")
    control = bytearray()
    output = bytearray()
    interrupted = None
    abort_code = None

    def interrupt(signum, _frame):
        nonlocal interrupted
        if interrupted is None:
            interrupted = signum

    def abort(code, detail):
        nonlocal abort_code
        if abort_code is not None:
            return
        abort_code = code
        # Stop acknowledging lifecycle transitions before signalling the adapter.
        # A native daemon may continue independently; no new activation is admitted.
        try:
            selector.unregister(parent)
        except KeyError:
            pass
        try:
            parent.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass
        if proc.poll() is None:
            try:
                proc.send_signal(signal.SIGINT if code == 130 else signal.SIGTERM)
            except ProcessLookupError:
                pass
        view.end_remote(interrupted=True)
        view.reset_terminal()
        view.write(detail + "\n")

    handlers = {sig: signal.signal(sig, interrupt) for sig in (signal.SIGINT, signal.SIGTERM)}
    try:
        while selector.get_map() or proc.poll() is None:
            # Regular-file reads are bounded and never wait for producer input.
            # The next turn remains runnable under a continuously busy journal.
            growing = journal.batch(view) if abort_code is None else False
            view.poll()
            ready = selector.select(0 if growing else POLL_INTERVAL)
            if interrupted is not None:
                abort(128 + interrupted, "Interrupted; waiting for execution adapter to exit.")
            for key, _ in ready:
                kind = key.data
                if kind == "control":
                    if abort_code is not None:
                        continue
                    # All previous native writes precede this handshake.
                    # Prompts/NH receive the terminal fd only after acknowledgement.
                    journal.boundary(view)
                    data = parent.recv(65536)
                    if not data:
                        selector.unregister(parent)
                        continue
                    control.extend(data)
                    while b"\n" in control:
                        line, _, rest = control.partition(b"\n")
                        control[:] = rest
                        try:
                            view.event(*line.decode().split("\t", 2))
                            if interrupted is not None:
                                abort(128 + interrupted, "Interrupted before phase admission.")
                                break
                            parent.sendall(b"ok\n")
                        except (ValueError, OSError) as error:
                            abort(1, f"Operator phase protocol rejected: {error}")
                            break
                    continue
                data = os.read(key.fd, 65536)
                if not data:
                    selector.unregister(key.fileobj)
                else:
                    output.extend(data)
        if abort_code is None:
            journal.boundary(view)
        status = proc.wait()
        status = status if status >= 0 else 128 - status
        if abort_code is not None:
            status = abort_code
        elif interrupted is not None:
            status = 128 + interrupted
        if status == 0 and (not view.phases or any(
                p not in ("done", "skipped") for p in view.phases.values())):
            view.write("! Incomplete lifecycle sequence\n")
            status = 1
        view.finish(status)
        sys.stdout.buffer.write(output)
        sys.stdout.buffer.flush()
        return status
    except BaseException:
        journal.retain = True
        raise
    finally:
        selector.close()
        parent.close()
        view.end_remote(interrupted=True)
        view.reset_terminal()
        if proc.poll() is None:
            proc.terminate()
            proc.wait()
        journal.close()
        for sig, handler in handlers.items():
            signal.signal(sig, handler)


if __name__ == "__main__":
    sys.exit(run(sys.argv[1], sys.argv[2:]))
