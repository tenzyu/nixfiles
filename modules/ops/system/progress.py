"""Route lifecycle events to ROM and NH; never draw a terminal frame."""
from __future__ import annotations

import collections
from dataclasses import dataclass
import json, os, re, selectors, shutil, signal, socket, subprocess, sys, tempfile, termios, time
from pathlib import Path
from typing import Any

from lifecycle import Lifecycle
from telemetry import (
    BarrierRecord, BuildLogRecord, MsgRecord, NixRecord, ProgressRecord, RemoteTelemetry, parse_nix_dict,
)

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


def native_record(line: bytes) -> NixRecord | None:
    if not line.startswith(b"@nix "):
        return None
    try:
        return parse_nix_dict(json.loads(line[5:]))
    except (ValueError, UnicodeError, RecursionError):
        return None


def native_message(line: bytes, event: NixRecord | None) -> str | None:
    """Decode only diagnostic messages; activity records belong to ROM."""
    match event:
        case MsgRecord(msg=msg) | BuildLogRecord(msg=msg): return msg
        case ProgressRecord() | BarrierRecord(): return None
        case None: return line.decode(errors="replace").rstrip("\r\n")


def progress_key(event: NixRecord | None) -> int | None:
    # Native resProgress is a cumulative snapshot; all other records are ordering barriers.
    return event.id if isinstance(event, ProgressRecord) else None


def routine(text: str | None) -> bool:
    return text is not None and any(pattern.fullmatch(text) for pattern in ROUTINE)


# Native commands append to a regular file, never to a pipe drained by the UI.
# Bounded reader work and bounded monitor buffering are independent contracts.
READ_BYTES = MAX_RECORD = 64 * 1024
MONITOR_CAPACITY = 1024 * 1024
POLL_INTERVAL, HANDOFF_SECONDS = 0.025, 2.0


@dataclass(frozen=True)
class Buffering: partial: bytes = b""

@dataclass(frozen=True)
class Discarding: pass

JournalState = Buffering | Discarding


class Journal:
    def __init__(self):
        root = Path(os.environ.get("XDG_STATE_HOME") or Path.home() / ".local/state") / "nixfiles/operator"
        root.mkdir(mode=0o700, parents=True, exist_ok=True)
        self.directory = Path(tempfile.mkdtemp(prefix="operation-", dir=root))
        self.path = self.directory / "native.log"
        self.writer, self.reader = self.path.open("ab", buffering=0), self.path.open("rb", buffering=0)
        self.state: JournalState = Buffering()
        self.retain = False

    def batch(self, view: Transcript) -> bool:
        data = self.reader.read(READ_BYTES)
        if not data:
            return False
        match self.state:
            case Discarding():
                _, sep, data = data.partition(b"\n")
                if not sep: return True
                partial = b""
            case Buffering(partial=partial): pass
        records = (partial + data).split(b"\n")
        tail = records.pop()
        for record in records:
            view.incomplete_observation() if len(record) > MAX_RECORD else view.native(record + b"\n")
        if len(tail) > MAX_RECORD:
            self.state = Discarding()
            view.incomplete_observation()
        else:
            self.state = Buffering(tail)
        return True

    def boundary(self, view: Transcript) -> None:
        # Do not replay an unbounded backlog in the producer's phase-ack critical path.
        deadline = time.monotonic() + 0.25
        while time.monotonic() < deadline:
            if not self.batch(view):
                if isinstance(self.state, Buffering) and self.state.partial:
                    view.native(self.state.partial + b"\n")
                self.state = Buffering()
                return
            view.poll()
        if self.reader.tell() < self.path.stat().st_size or (isinstance(self.state, Buffering) and self.state.partial):
            self.reader.seek(0, os.SEEK_END)
            self.state = Buffering()
            view.incomplete_observation()

    def close(self) -> None:
        self.writer.close(); self.reader.close()
        if not self.retain:
            self.path.unlink(); self.directory.rmdir()


class ProjectionBuffer:
    """Ordered structural records plus latest, unsent cumulative snapshots."""
    def __init__(self, capacity: int = MONITOR_CAPACITY):
        self.capacity, self.pending, self.latest = capacity, bytearray(), {}
        self.snapshot_bytes = self.received_records = self.received_bytes = self.conflated_records = self.peak_bytes = 0

    def metrics(self) -> dict[str, int]:
        return {
            "received_records": self.received_records, "received_bytes": self.received_bytes,
            "conflated_records": self.conflated_records, "peak_pending_bytes": self.peak_bytes, "pending_bytes": self.size(),
        }

    def __bool__(self) -> bool: return bool(self.pending or self.latest)
    def size(self) -> int: return len(self.pending) + self.snapshot_bytes

    def seal(self) -> None:
        self.pending.extend(b"".join(self.latest.values()))
        self.latest.clear(); self.snapshot_bytes = 0

    def offer(self, data: bytes, key: int | None) -> None:
        self.received_records += 1; self.received_bytes += len(data)
        previous = self.latest.get(key, b"") if key is not None else b""
        size = self.size() - len(previous) + len(data)
        if size > self.capacity:
            raise BufferError(f"ROM {'structural event' if key is None else 'distinct activity'} backlog")
        if key is None:
            self.seal(); self.pending.extend(data)
        else:
            if self.latest.pop(key, None) is not None: self.conflated_records += 1
            self.latest[key] = data
            self.snapshot_bytes += len(data) - len(previous)
        self.peak_bytes = max(self.peak_bytes, size)

    def pump(self, fd: int) -> None:
        if not self.pending and self.latest: self.seal()
        if not self.pending: return
        try: del self.pending[:os.write(fd, self.pending)]
        except BlockingIOError: return


class Monitor:
    """One phase-scoped, bounded projection; never owns native execution."""
    def __init__(self, executable: str, stream: Any, directory: Path, telemetry_path: Path | None):
        self.outcome = directory / "outcome"
        self.outcome.unlink(missing_ok=True)
        env = dict(os.environ, NIXFILES_ROM_OUTCOME_FILE=str(self.outcome))
        env.pop("NIXFILES_ROM_TELEMETRY_FILE", None)
        if telemetry_path is not None: env["NIXFILES_ROM_TELEMETRY_FILE"] = str(telemetry_path)
        self.proc = subprocess.Popen(
            [executable, "--platform", "nix", "--legend", "compact", "--summary", "concise"],
            stdin=subprocess.PIPE, stdout=stream, stderr=stream, env=env, bufsize=0,
        )
        os.set_blocking(self.proc.stdin.fileno(), False)
        self.queue = ProjectionBuffer()

    def offer(self, data: bytes, key: int | None = None) -> None: self.queue.offer(data, key)

    def pump(self) -> None:
        if self.proc.poll() is not None: raise BrokenPipeError("ROM exited")
        self.queue.pump(self.proc.stdin.fileno())

    def finish(self, verified: bool) -> bool:
        deadline = time.monotonic() + HANDOFF_SECONDS
        try:
            while self.queue:
                self.pump()
                if time.monotonic() >= deadline: return False
                if self.queue: time.sleep(POLL_INTERVAL)
            self.outcome.write_text("verified\n" if verified else "stopped\n", encoding="ascii")
            self.proc.stdin.close()
            return self.proc.wait(timeout=max(0.01, deadline - time.monotonic())) == 0
        except (OSError, subprocess.TimeoutExpired): return False
        finally: self.cancel()

    def cancel(self) -> None:
        if self.proc.poll() is None: self.proc.kill()
        self.proc.stdin.close()
        try: self.proc.wait(timeout=0.25)
        except subprocess.TimeoutExpired: pass
        self.outcome.unlink(missing_ok=True)


class Transcript:
    """One writer at a time: ROM for a native operation, then NH or the prompt."""
    def __init__(self, stream: Any, action: str, journal: Journal | None = None):
        self.stream, self.journal, self.action = stream, journal, action
        self.started = self.since = time.monotonic()
        self.lifecycle = Lifecycle(action)
        self.durations: collections.Counter[str] = collections.Counter()
        self.peer = self.evaluator = ""
        self.monitor: Monitor | None = None
        self.monitor_phase: str | None = None
        self.rom = shutil.which("nixfiles-rom")
        self.monitor_failed = self.telemetry_requested = False
        self.projection_observations: list[dict[str, Any]] = []
        self.recent: collections.deque[str] = collections.deque(maxlen=12)
        self.tty = stream.isatty() and os.environ.get("TERM") != "dumb"
        self.color = self.tty and "NO_COLOR" not in os.environ
        self.telemetry: RemoteTelemetry | None = None
        self.status_path = journal.directory / "remote-status" if journal is not None else None

    def newline(self) -> str:
        if self.tty:
            try:
                translate = termios.OPOST | termios.ONLCR
                if termios.tcgetattr(self.stream.fileno())[1] & translate != translate: return "\r\n"
            except (OSError, ValueError, termios.error): return "\r\n"
        return "\n"

    def write(self, text: str) -> None:
        self.stream.write(text.replace("\n", self.newline())); self.stream.flush()

    def heading(self, text: str) -> None:
        self.write(f"{'\x1b[32m>\x1b[0m' if self.color else '>'} {text}\n")

    def reset_terminal(self) -> None:
        if self.tty: self.write("\x1b[?2026l\x1b[?25h\x1b[0m")

    def start_monitor(self) -> None:
        if self.monitor is not None or self.monitor_failed or not self.tty or self.journal is None:
            return
        self.monitor_phase = self.lifecycle.current
        try:
            if self.rom is None: raise OSError("ROM unavailable")
            self.monitor = Monitor(
                self.rom, self.stream, self.journal.directory,
                self.status_path if self.lifecycle.current == "remote" else None,
            )
        except OSError as error:
            self.incomplete_projection(str(error))

    def record_projection(self, proc: Monitor | None, state: str, reason: str | None = None) -> None:
        row: dict[str, Any] = {"phase": self.monitor_phase, "state": state, "reason": reason}
        if proc is not None: row.update(proc.queue.metrics())
        self.projection_observations.append(row)

    def retire_monitor(self, proc: Monitor | None, reason: str) -> None:
        self.monitor_failed = True
        if self.journal is not None: self.journal.retain = True
        self.record_projection(proc, "retired", reason)

    def incomplete_projection(self, reason: str = "observation incomplete") -> None:
        if self.monitor_failed and self.monitor is None: return
        proc, self.monitor = self.monitor, None
        self.retire_monitor(proc, reason)
        if proc is None: return
        proc.cancel()
        try:
            fd = os.open(f"/proc/self/fd/{self.stream.fileno()}", os.O_WRONLY | os.O_NONBLOCK | os.O_NOCTTY)
            try:
                os.write(fd, b"\x1b[?2026l\x1b[?25h\x1b[0m\r\x1b[2K" +
                         f"Live monitor retired ({self.monitor_phase}: {reason}); native operation continues.{self.newline()}".encode())
            finally: os.close(fd)
        except (OSError, ValueError): pass

    def incomplete_observation(self) -> None:
        if self.telemetry is not None: self.telemetry.nix.partial = True
        self.incomplete_projection()

    def stop_monitor(self, verified: bool = False) -> None:
        proc, self.monitor = self.monitor, None
        if proc is not None:
            self.record_projection(proc, "finished") if proc.finish(verified) else self.retire_monitor(proc, "ROM handoff failed")
        if proc is not None or self.monitor_failed: self.reset_terminal()
        if self.monitor_failed:
            self.heading(f"Live monitor retired ({self.monitor_phase}: {self.projection_observations[-1]['reason']}); native operation remains authoritative")
        self.monitor_failed = False

    def poll(self) -> None:
        if self.telemetry is not None: self.telemetry.poll()
        if self.monitor is not None:
            try: self.monitor.pump()
            except OSError as error: self.incomplete_projection(str(error))

    def end_remote(self, interrupted: bool = False) -> None:
        telemetry, self.telemetry = self.telemetry, None
        if telemetry is None:
            self.stop_monitor(verified=not interrupted); return
        telemetry.poll()
        try:
            record = telemetry.report(time.monotonic(), interrupted)
            self.stop_monitor(verified=not interrupted)
        finally: telemetry.close()
        self.profile_observation("remote-observation.json", record, "Remote")
        self.heading(record["host_summary"]); self.heading(record["nix_http_summary"])

    def profile_observation(self, filename: str, data: Any, label: str) -> None:
        if events := os.environ.get("NIXFILES_PROFILE_EVENTS"):
            try: Path(events).with_name(filename).write_text(json.dumps(data) + "\n")
            except OSError: self.heading(f"{label} profile observation unavailable")

    def native(self, data: bytes) -> None:
        event, phase = native_record(data), self.lifecycle.current
        if self.telemetry is not None and phase == "remote" and not self.lifecycle.paused:
            self.telemetry.nix.ingest_record(event)
        text = native_message(data, event)
        if routine(text):
            self.recent.append(text[-4096:]); return
        if self.monitor is None and phase in HEADINGS and not self.lifecycle.paused and data.strip():
            self.start_monitor()
        if self.monitor is not None:
            try: self.monitor.offer(data, progress_key(event))
            except BufferError as error: self.incomplete_projection(str(error))
        if text is not None:
            self.recent.append(text[-4096:])
            if self.monitor is None and self.journal is not None: self.journal.retain = True

    def event(self, verb: str, key: str, detail: str) -> None:
        if verb == "init" and not detail: raise ValueError("missing operator detail")
        if verb not in ("peer", "telemetry"): self.lifecycle.accept(verb, key)
        elif not self.lifecycle.plan: raise ValueError("event before operator phase plan")
        match verb:
            case "init":
                host, _, self.evaluator = detail.rpartition(" · ")
                self.write(host + "\n")
            case "peer": self.peer = detail
            case "telemetry":
                if key != "remote" or self.lifecycle.current != key or self.lifecycle.paused or self.telemetry_requested:
                    raise ValueError("telemetry outside remote realisation")
                self.telemetry_requested = True
                if self.tty:
                    try: self.telemetry = RemoteTelemetry(*detail.split(" ", 1), status_path=self.status_path)
                    except (OSError, ValueError, TypeError): pass
                    self.start_monitor()
            case "skip" if key == "remote": self.heading("System closure already available")
            case "start":
                self.since = time.monotonic(); self.recent.clear()
                if key in ("evaluation", "local"): self.heading(f"{HEADINGS[key]} ({self.evaluator})")
                elif key == "remote": self.heading(f"{HEADINGS[key]} {self.peer or 'remote builder'}")
                elif key == "import": self.heading(HEADINGS[key])
            case "pause":
                self.stop_monitor(); self.record_time(key); self.heading("Authentication required")
            case "resume": self.record_time("auth")
            case "done":
                self.end_remote() if key == "remote" else self.stop_monitor(verified=True)
                self.record_time(key)

    def record_time(self, key: str) -> None:
        now = time.monotonic(); self.durations[key] += now - self.since; self.since = now

    def finish(self, status: int) -> None:
        self.end_remote(interrupted=bool(status))
        self.profile_observation("projection-observation.json", self.projection_observations, "ROM")
        if status and self.recent:
            self.heading("Recent native diagnostics")
            for text in self.recent: self.write(text + "\n")
        if self.journal is not None:
            self.journal.retain |= bool(status)
            if self.journal.retain: self.heading(f"Native log: {self.journal.path}")
        if self.lifecycle.current:
            self.record_time("auth" if self.lifecycle.paused else self.lifecycle.current)
        if self.durations and not os.environ.get("NIXFILES_PROFILE_EVENTS"):
            self.heading(" · ".join(f"{key} {seconds:.1f}s" for key, seconds in self.durations.items()))
        elapsed = time.monotonic() - self.started
        if status:
            outcome = "interrupted" if status in (130, 143) else "failed"
            self.write(f"! {self.action.capitalize()} {outcome} (exit {status}, {elapsed:.1f}s)\n")
        else:
            self.heading(f"{self.action.capitalize()} complete ({elapsed:.1f}s)")


def run(script: str, args: list[str]) -> int:
    journal, view = Journal(), None
    view = Transcript(sys.stderr, args[0], journal)
    parent, child = socket.socketpair()
    tty = os.dup(sys.stderr.fileno())
    env = dict(os.environ, NIXFILES_UI_FD=str(child.fileno()), NIXFILES_TTY_FD=str(tty))
    try:
        proc = subprocess.Popen(
            ["bash", script, *args], env=env, pass_fds=(child.fileno(), tty),
            stdout=subprocess.PIPE, stderr=journal.writer,
        )
    except BaseException:
        journal.close(); parent.close(); raise
    finally:
        child.close(); os.close(tty)
    selector = selectors.DefaultSelector()
    selector.register(parent, selectors.EVENT_READ, "control")
    selector.register(proc.stdout, selectors.EVENT_READ, "stdout")
    control, output = bytearray(), bytearray()
    interrupted: int | None = None
    abort_code: int | None = None

    def interrupt(signum, _frame):
        nonlocal interrupted
        if interrupted is None: interrupted = signum

    def abort(code: int, detail: str) -> None:
        nonlocal abort_code
        if abort_code is not None: return
        abort_code = code
        for fn in (lambda: selector.unregister(parent), lambda: parent.shutdown(socket.SHUT_RDWR)):
            try: fn()
            except (KeyError, OSError): pass
        if proc.poll() is None:
            try: proc.send_signal(signal.SIGINT if code == 130 else signal.SIGTERM)
            except ProcessLookupError: pass
        view.end_remote(interrupted=True); view.reset_terminal(); view.write(detail + "\n")

    handlers = {sig: signal.signal(sig, interrupt) for sig in (signal.SIGINT, signal.SIGTERM)}
    try:
        while selector.get_map() or proc.poll() is None:
            growing = journal.batch(view) if abort_code is None else False
            view.poll()
            ready = selector.select(0 if growing else POLL_INTERVAL)
            if interrupted is not None:
                abort(128 + interrupted, "Interrupted; waiting for execution adapter to exit.")
            for key, _ in ready:
                if key.data == "control":
                    if abort_code is not None: continue
                    journal.boundary(view)
                    if not (data := parent.recv(65536)):
                        selector.unregister(parent); continue
                    control.extend(data)
                    while b"\n" in control:
                        line, _, rest = control.partition(b"\n"); control[:] = rest
                        try:
                            view.event(*line.decode().split("\t", 2))
                            if interrupted is not None:
                                abort(128 + interrupted, "Interrupted before phase admission."); break
                            parent.sendall(b"ok\n")
                        except (ValueError, OSError) as error:
                            abort(1, f"Operator phase protocol rejected: {error}"); break
                elif data := os.read(key.fd, 65536):
                    output.extend(data)
                else:
                    selector.unregister(key.fileobj)
        if abort_code is None: journal.boundary(view)
        status = proc.wait()
        status = abort_code if abort_code is not None else (128 + interrupted if interrupted is not None else (status if status >= 0 else 128 - status))
        if status == 0 and not view.lifecycle.complete:
            view.write("! Incomplete lifecycle sequence\n"); status = 1
        view.finish(status); sys.stdout.buffer.write(output); sys.stdout.buffer.flush()
        return status
    except BaseException:
        journal.retain = True; raise
    finally:
        selector.close(); parent.close()
        view.end_remote(interrupted=True); view.reset_terminal()
        if proc.poll() is None: proc.terminate(); proc.wait()
        journal.close()
        for sig, handler in handlers.items(): signal.signal(sig, handler)


if __name__ == "__main__":
    sys.exit(run(sys.argv[1], sys.argv[2:]))
