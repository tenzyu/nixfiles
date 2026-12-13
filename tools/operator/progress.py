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

ROUTINE = (
    re.compile(r"iets: input '[^'\n]+' is not in the store \(/nix/store/[^)\n]+\), fetching it"),
    re.compile(r"trace: (?:LazyVim/LazyVim|folke/lazy\.nvim): Using source \([^()\n]+\)"),
    re.compile(r"re-evaluating: [^\n]+"),
)
MONITORED = {"evaluation", "remote", "import", "local"}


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
        self.recent = collections.deque(maxlen=12)
        self.tty = stream.isatty() and os.environ.get("TERM") != "dumb"
        self.color = self.tty and "NO_COLOR" not in os.environ
        self.evaluator = ""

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
        if self.rom is not None:
            try:
                self.monitor = subprocess.Popen(
                    [self.rom, "--platform", "nix", "--legend", "compact", "--summary", "concise"],
                    stdin=subprocess.PIPE, stdout=self.stream, stderr=self.stream,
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

    def native(self, data):
        text = message(data)
        if routine(text):
            self.recent.append(text)
            return
        if self.monitor is not None:
            try:
                self.monitor.stdin.write(data)
                self.monitor.stdin.flush()
                return
            except BrokenPipeError:
                self.stop_monitor()
                self.heading("Native monitor ended; continuing with diagnostics")
        if text is not None:
            self.write(text.rstrip("\n") + "\n")

    def event(self, verb, key, detail):
        if verb == "init":
            host, _, evaluator = detail.rpartition(" · ")
            self.evaluator = evaluator
            self.write(host + "\n")
            order = ("evaluation", "authentication", "remote", "import", "root") if key == "remote" else ("local",)
            if self.action != "build":
                order += ("activation",)
            self.phases = dict.fromkeys(order, "pending")
            return
        if verb == "peer":
            self.peer = detail
            return
        if verb == "detail":
            return  # Internal evaluator substeps are not user operations.
        if key not in self.phases:
            raise ValueError(f"unknown lifecycle phase: {key}")
        if verb == "start":
            if self.current is not None:
                raise ValueError("overlapping lifecycle phases")
            self.current = key
            self.phases[key] = "running"
            self.recent.clear()
            self.passthrough = key == "activation"
            headings = {
                "evaluation": f"Evaluating configuration ({self.evaluator})",
                "remote": f"Building on {self.peer or 'remote builder'}",
                "import": "Importing system closure",
                "local": f"Building configuration ({self.evaluator})",
            }
            if key in MONITORED:
                self.heading(headings[key])
                self.start_monitor()
        elif verb == "pause":
            if self.current != key:
                raise ValueError("pause outside active phase")
            self.stop_monitor()
            self.passthrough = True
            self.heading("Authentication required")
        elif verb == "done":
            if self.current != key:
                raise ValueError("completion outside active phase")
            monitor_status = self.stop_monitor()
            if monitor_status not in (None, 0):
                self.write("! Monitor ended abnormally; native result verified\n")
            self.phases[key] = "done"
            self.current = None
            self.passthrough = False
        elif verb == "skip":
            if self.phases[key] != "pending":
                raise ValueError("skip outside pending phase")
            self.phases[key] = "skipped"
            if key == "remote":
                self.heading("System closure already available")
        else:
            raise ValueError(f"unknown lifecycle event: {verb}")

    def finish(self, status):
        self.stop_monitor()
        if status and self.recent:
            self.heading("Recent evaluation messages")
            for text in self.recent:
                self.write(text + "\n")
        elapsed = time.monotonic() - self.started
        if status:
            self.write(f"! {self.action.capitalize()} failed (exit {status}, {elapsed:.1f}s)\n")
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
            if view.passthrough:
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

    try:
        while selector.get_map():
            ready = selector.select()
            for key, _ in ready:
                kind = key.data
                if kind == "stderr":
                    drain_stderr()
                    continue
                if kind == "control":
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
                        view.event(*line.decode().split("\t", 2))
                        parent.sendall(b"ok\n")
                    continue
                data = os.read(key.fd, 65536)
                if not data:
                    selector.unregister(key.fileobj)
                else:
                    output.extend(data)
        status = proc.wait()
        status = status if status >= 0 else 128 - status
        if status == 0 and (not view.phases or any(
                p not in ("done", "skipped") for p in view.phases.values())):
            view.write("! Incomplete lifecycle sequence\n")
            status = 1
        view.finish(status)
        sys.stdout.buffer.write(output)
        sys.stdout.buffer.flush()
        return status
    except KeyboardInterrupt:
        # The controlling terminal signals the foreground group, including ROM
        # and the native command. Reap our direct child before returning.
        if proc.poll() is None:
            proc.send_signal(signal.SIGINT)
            try:
                proc.wait(timeout=2)
            except subprocess.TimeoutExpired:
                proc.terminate()
                try:
                    proc.wait(timeout=2)
                except subprocess.TimeoutExpired:
                    proc.kill()
                    proc.wait()
        view.stop_monitor()
        view.reset_terminal()
        view.write("\nInterrupted\n")
        return 130
    finally:
        selector.close()
        parent.close()


if __name__ == "__main__":
    sys.exit(run(sys.argv[1], sys.argv[2:]))
