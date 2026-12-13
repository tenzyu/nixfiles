"""Render operator phase events and native Nix Activity events; never schedule work."""
import collections
import dataclasses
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
import unicodedata
from urllib.parse import urlsplit

PHASES = {
    "evaluation": "Evaluation",
    "remote": "Remote realisation",
    "import": "Runtime closure import",
    "root": "Local GC root",
    "local": "Local realisation",
    "activation": "System activation",
}
# Nix ActivityType and ResultType (logging.hh), also emitted by iets.
COPY_PATH, FILE_TRANSFER, COPY_PATHS, BUILDS, BUILD = 100, 101, 103, 104, 105
SUBSTITUTE, PROGRESS, BUILD_LOG = 108, 105, 101
ANSI = re.compile(r"\x1b\[[0-?]*[ -/]*[@-~]")
INPUT_FETCH = re.compile(r"iets: input '([^'\n]+)' is not in the store \(/nix/store/[^)\n]+\), fetching it")
SOURCE_TRACE = re.compile(r"trace: (?:LazyVim/LazyVim|folke/lazy\.nvim): Using source \([^()\n]+\)")



def clean(text):
    return "".join(c for c in ANSI.sub("", str(text)) if c in "\n\t" or c.isprintable())


def cell_width(text):
    return sum(0 if unicodedata.combining(c) else 2 if unicodedata.east_asian_width(c) in "WF" else 1 for c in text)


def fit(text, width):
    out, cells = [], 0
    for c in clean(text).replace("\n", " ").replace("\t", " "):
        n = 0 if unicodedata.combining(c) else 2 if unicodedata.east_asian_width(c) in "WF" else 1
        if cells + n > width:
            return "".join(out)
        out.append(c)
        cells += n
    return "".join(out)


class NativeProgress:
    def __init__(self):
        self.activities = {}
        self.counts = {}
        self.tail = collections.deque(maxlen=12)
        self.inputs = set()
        self.notice = ""
        self.routine = collections.deque(maxlen=12)

    def message(self, text):
        match = INPUT_FETCH.fullmatch(text)
        if match:
            self.inputs.add(match[1])
            self.notice = f"Fetching locked inputs ({len(self.inputs)} requested): {match[1]}"
        elif SOURCE_TRACE.fullmatch(text):
            self.notice = text.removeprefix("trace: ")
        elif re.fullmatch(r"re-evaluating: [^\n]+", text):
            self.notice = "Refreshing evaluation cache"
        else:
            first = clean(text).split("\n", 1)[0]
            if re.match(r"^(these [0-9]+ (derivations|paths) will be (built|fetched)|this (derivation|path) will be (built|fetched))", first):
                self.notice = first.rstrip(":")
            else:
                return text
        self.routine.append(text)
        return None

    def ingest(self, line):
        if not line.startswith("@nix "):
            return self.message(line)
        try:
            event = json.loads(line[5:])
        except ValueError:
            return line
        if not isinstance(event, dict):
            return line
        action, aid, typ = (event.get(k) for k in ("action", "id", "type"))
        fields = event.get("fields")
        fields = fields if isinstance(fields, list) else []
        if action == "msg":
            message = event.get("msg")
            if not isinstance(message, str):
                return line
            return self.message(message)
        if type(aid) is not int:
            return None
        if action == "start" and type(typ) is int:
            name = fields[0] if fields and isinstance(fields[0], str) else ""
            if name.startswith("/nix/store/"):
                name = name.rsplit("/", 1)[-1]
                name = re.sub(r"^[0-9a-z]{32}-", "", name).removesuffix(".drv")
            elif typ == FILE_TRANSFER and name.startswith(("https://", "http://")):
                try:
                    url = urlsplit(name)
                    host = url.hostname
                    if host:
                        name = "from " + host + (f":{url.port}" if url.port else "")
                except ValueError:
                    name = "from HTTP cache"
            self.activities[aid] = (typ, name)
        elif action == "stop":
            self.activities.pop(aid, None)
            self.counts.pop(aid, None)
        elif action == "result" and aid in self.activities:
            if typ == PROGRESS and len(fields) == 4 and all(type(v) is int and v >= 0 for v in fields):
                self.counts[aid] = tuple(fields)
            elif typ == BUILD_LOG and fields and isinstance(fields[0], str):
                self.tail.append(fields[0])
        return None

    def view(self, phase):
        relevant = (COPY_PATH, SUBSTITUTE, FILE_TRANSFER) if phase == "import" else (BUILD, COPY_PATH, SUBSTITUTE, FILE_TRANSFER)
        active = [(typ, name) for typ, name in self.activities.values() if typ in relevant]
        names = {BUILD: "Building", COPY_PATH: "Copying", SUBSTITUTE: "Substituting", FILE_TRANSFER: "Fetching"}
        detail = ""
        if active:
            typ, name = active[-1]
            detail = f"{names[typ]} {name}".strip()
            if len(active) > 1:
                detail += f" · {len(active)} active"
            if phase == "evaluation" and self.inputs:
                detail += f" · {len(self.inputs)} inputs requested"
        # Multiple overlapping aggregates are not an invocation-wide denominator.
        kinds = (COPY_PATHS,) if phase == "import" else (BUILDS, COPY_PATHS)
        for kind in kinds:
            ids = [i for i, (typ, _) in self.activities.items() if typ == kind]
            if len(ids) != 1 or ids[0] not in self.counts:
                continue
            done, expected, running, failed = self.counts[ids[0]]
            if expected > 0 and done <= expected:
                unit = "builds" if kind == BUILDS else "paths"
                count = f"{done}/{expected} {unit} completed · {running} running"
                if failed:
                    count += f" · {failed} failed"
                return detail or self.notice, count, done / expected
        return detail or self.notice, ("Total not reported" if active else ""), None


@dataclasses.dataclass
class Phase:
    state: str = "pending"
    started: float = 0
    elapsed: float = 0
    detail: str = ""

    def duration(self, now):
        return self.elapsed + (now - self.started if self.state == "running" else 0)


class View:
    def __init__(self, stream, action):
        self.stream = stream
        size = self.size()
        self.live = stream.isatty() and os.environ.get("TERM") != "dumb"
        self.color = self.live and "NO_COLOR" not in os.environ
        self.action = action
        self.started = time.monotonic()
        self.phases = {}
        self.title = ""
        self.peer = ""
        self.current = None
        self.paused = False
        self.frame = ()
        self.frame_size = size
        self.native = NativeProgress()
        self.last_paint = 0.0

    def size(self):
        try:
            size = os.get_terminal_size(self.stream.fileno())
            return os.terminal_size((size.columns or 80, size.lines or 24))
        except OSError:
            return shutil.get_terminal_size((80, 24))

    def drawable(self):
        size = self.size()
        return self.live and size.columns >= 45 and size.lines >= 12

    def write(self, text):
        self.stream.write(text)
        self.stream.flush()

    def clear(self):
        if self.frame and self.frame_size == self.size():
            self.write(f"\x1b[{len(self.frame)}A\r\x1b[J")
        self.frame = ()

    def draw(self, rendered, final):
        """Patch changed rows; never erase the dashboard on a timer tick."""
        size = self.size()
        old, new = self.frame, tuple(rendered)
        if old and self.frame_size != size:
            # Reflow invalidates physical cursor coordinates. Leave the old
            # frame in scrollback instead of erasing unrelated terminal text.
            old = ()
        if not self.drawable() or len(new) >= size.lines:
            self.frame = ()
            if final is not None:
                self.write("\n".join(new) + "\n")
            return
        chunks = []
        if not old:
            chunks.append("\n".join(new) + "\n")
        elif len(old) == len(new):
            for i, (before, after) in enumerate(zip(old, new)):
                if before != after:
                    distance = len(old) - i
                    chunks.append(f"\x1b[{distance}A\r{after}\x1b[K\x1b[{distance}B\r")
        else:
            chunks.append(f"\x1b[{len(old)}A\r")
            chunks.extend(row + "\x1b[K\n" for row in new)
            if len(old) > len(new):
                chunks.append("\x1b[J")
                # The cursor already stands immediately below the new frame.
        if chunks:
            # DEC synchronized output is optional; terminals that do not
            # implement it ignore these private mode sequences. The row
            # diff still works without it.
            self.write("\x1b[?2026h" + "".join(chunks) + "\x1b[?2026l")
        self.frame = new if final is None else ()
        self.frame_size = size

    def log(self, message):
        if message:
            self.clear()
            self.write(clean(message).rstrip("\n") + "\n")

    def event(self, verb, key, detail):
        now = time.monotonic()
        if verb == "init":
            order = key.split(",")
            if self.title or not detail or len(set(order)) != len(order) or any(name not in PHASES for name in order):
                raise ValueError("invalid or duplicate operator phase plan")
            if (self.action in ("switch", "boot")) != (order[-1] == "activation"):
                raise ValueError("phase plan conflicts with requested operation")
            self.title = detail
            self.phases = {name: Phase() for name in order}
            return
        if not self.title:
            raise ValueError("event before operator phase plan")
        if verb == "peer":
            self.peer = detail
            return
        if verb == "detail":
            if self.current is None:
                raise ValueError("detail outside active phase")
            self.phases[self.current].detail = detail
            return
        if key not in self.phases:
            raise ValueError(f"unknown phase: {key}")
        phase = self.phases[key]
        next_pending = next((name for name, p in self.phases.items() if p.state == "pending"), None)
        if verb in ("start", "skip"):
            if self.current is not None or key != next_pending:
                raise ValueError("out-of-order operator phase")
            if verb == "skip":
                if key not in ("remote", "import"):
                    raise ValueError("required phase cannot be skipped")
                phase.state, phase.detail = "skipped", detail
                return
            self.current = key
            phase.state, phase.started, phase.detail = "running", now, detail
            self.native = NativeProgress()
            if key == "activation":
                self.pause(key, detail)
            elif not self.drawable():
                self.log(f"> {PHASES[key]}: {detail}")
        elif verb == "pause":
            if self.current != key or self.paused:
                raise ValueError("pause outside running phase")
            self.pause(key, detail)
        elif verb == "resume":
            if self.current != key or not self.paused:
                raise ValueError("resume outside paused phase")
            self.paused = False
            phase.detail = detail
        elif verb == "done":
            if self.current != key:
                raise ValueError("completion outside active phase")
            phase.elapsed = phase.duration(now)
            phase.state, phase.detail = "done", detail
            self.current, self.paused = None, False
        else:
            raise ValueError(f"unknown event: {verb}")

    def pause(self, key, detail):
        self.clear()
        self.paused = True
        self.write(f"> {PHASES[key]}: {detail}\n")

    def paint(self, final=None, force=False):
        if not self.title or self.paused:
            return
        drawable = self.drawable()
        if not drawable and final is None:
            self.frame = ()
            return
        now = time.monotonic()
        if final is None and not force and now - self.last_paint < 1.0:
            return
        self.last_paint = now
        width = max(20, self.size().columns - 1)
        header = self.title
        if self.peer:
            host, _, rest = header.partition(" · ")
            header = f"{host} → {self.peer} · {rest}"
        rows = [(header, ""), ("─" * min(width, 70), "")]
        symbols = {"pending": ("○", "90"), "running": ("●", "36"), "done": ("✓", "32"),
                   "skipped": ("–", "90"), "failed": ("✗", "31")}
        for key, phase in self.phases.items():
            symbol, color = symbols[phase.state]
            status = (f"{int(phase.duration(now))}s" if phase.state == "running" else f"{phase.duration(now):.1f}s" if phase.state in ("done", "failed")
                      else "Skipped" if phase.state == "skipped" else "Pending")
            detail = phase.detail
            if phase.state == "running":
                activity, count, ratio = self.native.view(key)
                detail = activity or detail
                if key in ("remote", "import", "local") and not count:
                    count = "Total not reported"
            else:
                count, ratio = "", None
            label = f"{symbol} {PHASES[key]}"
            if phase.state in ("skipped", "done") and detail:
                label += f" ({detail})"
            rows.append((label, status))
            if phase.state == "running" and detail:
                rows.append((f"  {detail}", ""))
            if phase.state == "running" and count:
                if ratio is not None:
                    n = min(30, max(10, width - 5))
                    filled = round(ratio * n)
                    rows.append(("  [" + "#" * filled + "-" * (n - filled) + "]", ""))
                rows.append(("  " + count, ""))
        if final is not None:
            rows.append(("─" * min(width, 70), ""))
            status = (f"{self.action.capitalize()} complete" if final == 0 else
                      f"{self.action.capitalize()} interrupted (exit {final})" if final in (130, 143) else
                      f"{self.action.capitalize()} failed (exit {final})")
            rows.append((status, f"{now - self.started:.1f}s total"))
        rendered = []
        for left, right in rows:
            if not drawable:
                rendered.append(left + (" — " + right if right else ""))
                continue
            room = max(1, width - len(right) - (2 if right else 0))
            left = fit(left, room)
            text = left + (" " * max(2, width - cell_width(left) - len(right)) + right if right else "")
            if self.color and left and left[0] in "○●✓–✗":
                color = next(c for s, c in symbols.values() if s == left[0])
                text = f"\x1b[{color}m{text}\x1b[0m"
            rendered.append(text)
        self.draw(rendered, final)

    def finish(self, status):
        self.paused = False
        if self.current:
            phase = self.phases[self.current]
            phase.elapsed = phase.duration(time.monotonic())
            phase.state = "failed"
        if status and self.native.routine:
            self.log("Last routine evaluation/build messages:")
            for line in self.native.routine:
                self.log(line)
        if status and self.native.tail:
            self.log("Last native build log lines:")
            for line in self.native.tail:
                self.log(line)
        self.paint(status)


def run(script, args):
    view = View(sys.stderr, args[0])
    parent, child = socket.socketpair()
    env = dict(os.environ, NIXFILES_UI_FD=str(child.fileno()))
    proc = subprocess.Popen(["bash", script, *args], env=env, pass_fds=(child.fileno(),),
                            stdout=subprocess.PIPE, stderr=subprocess.PIPE)
    child.close()
    selector = selectors.DefaultSelector()
    selector.register(parent, selectors.EVENT_READ, "control")
    selector.register(proc.stderr, selectors.EVENT_READ, "stderr")
    selector.register(proc.stdout, selectors.EVENT_READ, "stdout")
    buffers = {"control": bytearray(), "stderr": bytearray()}
    output = bytearray()
    interrupted = None
    abort_code = None

    def interrupt(signum, _frame):
        nonlocal interrupted
        if interrupted is None:
            interrupted = signum

    def abort(code, message):
        nonlocal abort_code
        if abort_code is not None:
            return
        abort_code = code
        # Closing the acknowledged control channel rejects further stages,
        # including the activation-start barrier. Native commands retain the
        # controlling terminal; do not signal an unrelated process group.
        try:
            selector.unregister(parent)
        except KeyError:
            pass
        try:
            parent.shutdown(socket.SHUT_RDWR)
        except OSError:
            pass
        view.paused = False
        view.log(message)
        if proc.poll() is None:
            proc.send_signal(signal.SIGINT if code == 130 else signal.SIGTERM)

    handlers = {signum: signal.signal(signum, interrupt) for signum in (signal.SIGINT, signal.SIGTERM)}
    try:
        while selector.get_map() or proc.poll() is None:
            if interrupted is not None:
                abort(128 + interrupted, "Interrupted; waiting for the execution adapter to exit.")
            ready = selector.select(0.25)
            if interrupted is not None:
                abort(128 + interrupted, "Interrupted; waiting for the execution adapter to exit.")
            # Drain already-written stderr before acknowledging a phase boundary.
            for key, _ in sorted(ready, key=lambda pair: pair[0].data == "control"):
                stream, kind = key.fileobj, key.data
                if kind == "control" and abort_code is not None:
                    continue
                data = os.read(key.fd, 65536)
                if not data:
                    selector.unregister(stream)
                    if kind == "stderr" and buffers[kind]:
                        view.log(view.native.ingest(buffers[kind].decode(errors="replace")))
                        buffers[kind].clear()
                    continue
                if kind == "stdout":
                    output.extend(data)
                    continue
                if kind == "stderr" and view.paused:
                    # Interactive prompts may be unterminated; never wait for a newline.
                    view.write(data.decode(errors="replace"))
                    continue
                buf = buffers[kind]
                buf.extend(data)
                while b"\n" in buf:
                    line, _, rest = buf.partition(b"\n")
                    buf[:] = rest
                    text = line.decode(errors="replace").rstrip("\r")
                    if kind == "control":
                        try:
                            verb, phase, detail = text.split("\t", 2)
                            view.event(verb, phase, detail)
                            view.paint(force=verb != "detail")
                            parent.sendall(b"ok\n")
                        except (ValueError, OSError) as error:
                            abort(1, f"Operator phase protocol rejected: {error}")
                            break
                    else:
                        view.log(view.native.ingest(text))
            if abort_code is None:
                view.paint()
            if proc.poll() is not None and not ready:
                break
        status = proc.wait()
        status = status if status >= 0 else 128 - status
        if abort_code is not None:
            status = abort_code
        elif interrupted is not None:
            status = 128 + interrupted
        if status == 0 and (not view.phases or any(p.state not in ("done", "skipped") for p in view.phases.values())):
            view.log("Incomplete operator phase sequence; refusing to report success.")
            status = 1
        view.finish(status)
        sys.stdout.buffer.write(output)
        sys.stdout.buffer.flush()
        return status
    finally:
        selector.close()
        parent.close()
        if proc.poll() is None:
            proc.terminate()
            proc.wait()
        for signum, handler in handlers.items():
            signal.signal(signum, handler)


if __name__ == "__main__":
    sys.exit(run(sys.argv[1], sys.argv[2:]))
