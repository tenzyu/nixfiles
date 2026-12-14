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
import time

from telemetry import RemoteTelemetry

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


class Transcript:
    """One writer at a time: ROM for a native operation, then NH or the prompt."""
    def __init__(self, stream, action):
        self.stream = stream
        self.action = action
        self.started = time.monotonic()
        self.phases = {}
        self.current = None
        self.peer = ""
        self.monitor = None
        self.rom = shutil.which("nixfiles-rom")
        self.monitor_notice = False
        self.passthrough = False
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
        if self.monitor is not None or self.monitor_notice:
            return
        if self.rom is not None:
            try:
                env = dict(os.environ)
                env.pop("NIXFILES_ROM_TELEMETRY_FILE", None)
                if self.telemetry is not None and self.current == "remote":
                    env["NIXFILES_ROM_TELEMETRY_FILE"] = str(self.telemetry.path)
                self.monitor = subprocess.Popen(
                    [self.rom, "--platform", "nix", "--legend", "compact", "--summary", "concise"],
                    stdin=subprocess.PIPE, stdout=self.stream, stderr=self.stream, env=env,
                )
                return
            except OSError:
                self.rom = None
        if not self.monitor_notice:
            self.write("! ROM unavailable; showing native diagnostics\n")
            self.monitor_notice = True

    def stop_monitor(self):
        proc, self.monitor = self.monitor, None
        if proc is None:
            return
        try:
            proc.stdin.close()
        except BrokenPipeError:
            pass
        try:
            proc.wait(timeout=8)
        except subprocess.TimeoutExpired:
            proc.terminate()
            try:
                proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                proc.kill()
                proc.wait()
        self.reset_terminal()
        return proc.returncode

    def poll_telemetry(self):
        if self.telemetry is not None:
            self.telemetry.poll()

    def end_remote(self, interrupted=False):
        telemetry, self.telemetry = self.telemetry, None
        if telemetry is None:
            return self.stop_monitor()
        telemetry.poll()
        now = time.monotonic()
        summary = telemetry.observation.summary(now, telemetry.disconnected or interrupted)
        nix_summary = telemetry.nix.summary(now, interrupted)
        # End sampling at the phase boundary, not after the renderer exits.
        telemetry.stop()
        try:
            status = self.stop_monitor()
        finally:
            telemetry.close()
        self.heading(summary)
        self.heading(nix_summary)
        return status

    def native(self, data):
        if self.telemetry is not None and self.current == "remote" and not self.passthrough:
            self.telemetry.nix.ingest(data)
        text = message(data)
        if routine(text):
            self.recent.append(text)
            return
        # Native activities are ROM's responsibility. Empty/cache-hit phases
        # and authentication do not need a renderer process at all.
        if self.current in HEADINGS and not self.passthrough and data.startswith(b"@nix "):
            self.start_monitor()
        if self.monitor is not None:
            try:
                self.monitor.stdin.write(data)
                self.monitor.stdin.flush()
                return
            except BrokenPipeError:
                self.stop_monitor()
                self.monitor_notice = True
                self.heading("Native monitor ended; continuing with diagnostics")
        if text is not None:
            self.write(text.rstrip("\n") + "\n")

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
            self.passthrough = key == "activation"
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
            self.paused = self.passthrough = True
            self.heading("Authentication required")
        elif verb == "resume":
            if self.current != key or not self.paused:
                raise ValueError("resume outside paused phase")
            self.paused = self.passthrough = False
        elif verb == "done":
            if self.current != key or self.paused:
                raise ValueError("completion outside running phase")
            monitor_status = self.end_remote() if key == "remote" else self.stop_monitor()
            if monitor_status not in (None, 0):
                self.write("! Monitor ended abnormally; operation status comes from the native adapter\n")
            self.phases[key] = "done"
            self.current = None
            self.passthrough = False
        else:
            raise ValueError(f"unknown lifecycle event: {verb}")

    def finish(self, status):
        self.end_remote(interrupted=bool(status))
        if status and self.recent:
            self.heading("Recent evaluation messages")
            for text in self.recent:
                self.write(text + "\n")
        elapsed = time.monotonic() - self.started
        if status:
            outcome = "interrupted" if status in (130, 143) else "failed"
            self.write(f"! {self.action.capitalize()} {outcome} (exit {status}, {elapsed:.1f}s)\n")
        else:
            self.heading(f"{self.action.capitalize()} complete ({elapsed:.1f}s)")


def run(script, args):
    view = Transcript(sys.stderr, args[0])
    parent, child = socket.socketpair()
    env = dict(os.environ, NIXFILES_UI_FD=str(child.fileno()))
    proc = subprocess.Popen(["bash", script, *args], env=env,
                            pass_fds=(child.fileno(),),
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    child.close()
    selector = selectors.DefaultSelector()
    stderr = proc.stderr
    os.set_blocking(stderr.fileno(), False)
    selector.register(parent, selectors.EVENT_READ, "control")
    selector.register(stderr, selectors.EVENT_READ, "stderr")
    selector.register(proc.stdout, selectors.EVENT_READ, "stdout")
    control = bytearray()
    diagnostic = bytearray()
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
        view.end_remote(interrupted=True)
        view.reset_terminal()
        view.write(detail + "\n")
        if proc.poll() is None:
            try:
                proc.send_signal(signal.SIGINT if code == 130 else signal.SIGTERM)
            except ProcessLookupError:
                pass

    def flush_diagnostic():
        if diagnostic:
            view.native(bytes(diagnostic))
            diagnostic.clear()

    def drain_stderr():
        if stderr not in [k.fileobj for k in selector.get_map().values()]:
            return
        while True:
            try:
                data = os.read(stderr.fileno(), 65536)
            except BlockingIOError:
                return
            if not data:
                selector.unregister(stderr)
                flush_diagnostic()
                return
            if abort_code is not None or view.passthrough:
                # Prompts need not end with a newline. No rendering happens
                # while NH or the authentication command owns the terminal.
                view.stream.buffer.write(data)
                view.stream.buffer.flush()
                continue
            diagnostic.extend(data)
            while b"\n" in diagnostic:
                line, _, rest = diagnostic.partition(b"\n")
                diagnostic[:] = rest
                view.native(line + b"\n")

    handlers = {sig: signal.signal(sig, interrupt) for sig in (signal.SIGINT, signal.SIGTERM)}
    try:
        while selector.get_map() or proc.poll() is None:
            ready = selector.select(0.25)
            if interrupted is not None:
                abort(128 + interrupted, "Interrupted; waiting for execution adapter to exit.")
            for key, _ in ready:
                kind = key.data
                if kind == "stderr":
                    drain_stderr()
                    continue
                if kind == "control":
                    if abort_code is not None:
                        continue
                    # The producer's phase event follows all of its writes.
                    # Drain the stream before closing ROM or admitting a prompt.
                    drain_stderr()
                    data = parent.recv(65536)
                    if not data:
                        selector.unregister(parent)
                        continue
                    control.extend(data)
                    while b"\n" in control:
                        line, _, rest = control.partition(b"\n")
                        control[:] = rest
                        flush_diagnostic()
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
            view.poll_telemetry()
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
    finally:
        selector.close()
        parent.close()
        view.end_remote(interrupted=True)
        view.reset_terminal()
        if proc.poll() is None:
            proc.terminate()
            proc.wait()
        for sig, handler in handlers.items():
            signal.signal(sig, handler)


if __name__ == "__main__":
    sys.exit(run(sys.argv[1], sys.argv[2:]))
