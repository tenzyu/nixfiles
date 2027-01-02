"""Versioned, read-only host counters over the restricted builder SSH key."""
from __future__ import annotations

from dataclasses import dataclass
import json, os, re, shutil, subprocess, sys, tempfile, time
from pathlib import Path
from typing import Any

COMMAND, STALE_SECONDS = "nixfiles-build-telemetry-v1", 4
FIELDS = ("monotonic_ns", "rx_bytes", "tx_bytes", "cpu_busy", "cpu_total")
INTERFACE = re.compile(r"[A-Za-z0-9_.-]{1,15}")
DESTINATION = re.compile(r"[A-Za-z0-9._-]+@[A-Za-z0-9._-]+")
KEY = re.compile(r"/root/\.ssh/[A-Za-z0-9._-]+")
ACT_FILE_TRANSFER, RES_BUILD_LOG_LINE, RES_PROGRESS = 101, 101, 105


def _u64(v: Any) -> bool:
    return type(v) is int and 0 <= v < 2**64


@dataclass(frozen=True)
class MsgRecord: msg: str

@dataclass(frozen=True)
class BuildLogRecord: msg: str

@dataclass(frozen=True)
class ProgressRecord: id: int; done: int; expected: int; running: int; failed: int

@dataclass(frozen=True)
class BarrierRecord: action: str; id: int | None = None; kind: int | None = None; text: str | None = None; fields: Any = None

NixRecord = MsgRecord | BuildLogRecord | ProgressRecord | BarrierRecord


def parse_nix_dict(event: dict[str, Any] | None) -> NixRecord | None:
    if not isinstance(event, dict):
        return None
    action, kind, ident, fields = event.get("action"), event.get("type"), event.get("id"), event.get("fields")
    uid, ukind = (ident if _u64(ident) else None), (kind if type(kind) is int else None)
    if action == "msg" and isinstance(event.get("msg"), str):
        return MsgRecord(event["msg"])
    if action == "result" and ukind == RES_BUILD_LOG_LINE and isinstance(fields, list) and fields and isinstance(fields[0], str):
        return BuildLogRecord(fields[0])
    if action == "result" and ukind == RES_PROGRESS and uid is not None and isinstance(fields, list) and len(fields) == 4 and all(_u64(v) for v in fields):
        return ProgressRecord(uid, fields[0], fields[1], fields[2], fields[3])
    if action in ("start", "stop", "result"):
        text = event.get("text")
        return BarrierRecord(action, uid, ukind, text if isinstance(text, str) else None, fields)
    return None


@dataclass(frozen=True)
class Empty: started: float

@dataclass(frozen=True)
class SingleSample: first: dict[str, Any]; last_seen: float; clock_offset: float

@dataclass(frozen=True)
class Active:
    first: dict[str, Any]; last: dict[str, Any]; last_seen: float; clock_offset: float
    rates: tuple[float, float, float]; peak: float

@dataclass(frozen=True)
class Invalid: prior: Active | None = None

ObservationState = Empty | SingleSample | Active | Invalid


def cpu_counters(line: str) -> tuple[int, int]:
    # Guest ticks are already included in user/nice; exclude idle, iowait, steal.
    fields = line.split()
    if fields[0] != "cpu" or len(fields) < 9:
        raise ValueError("invalid aggregate CPU counters")
    ticks = [int(f) for f in fields[1:9]]
    return sum(ticks[i] for i in (0, 1, 2, 5, 6)), sum(ticks)


def sample(interface: str) -> dict[str, Any]:
    stats = Path("/sys/class/net") / interface / "statistics"
    busy, total = cpu_counters(Path("/proc/stat").read_text().splitlines()[0])
    return {
        "version": 1, "interface": interface, "monotonic_ns": time.monotonic_ns(),
        "rx_bytes": int((stats / "rx_bytes").read_text()), "tx_bytes": int((stats / "tx_bytes").read_text()),
        "cpu_busy": busy, "cpu_total": total,
    }


def serve(interface: str) -> int:
    if not INTERFACE.fullmatch(interface):
        return 2
    try:
        while True:
            print(json.dumps(sample(interface), separators=(",", ":")), flush=True)
            time.sleep(1)
    except (OSError, ValueError, IndexError):
        return 1


def decode(line: str | bytes) -> dict[str, Any]:
    row = json.loads(line)
    if (not isinstance(row, dict) or type(row.get("version")) is not int or row["version"] != 1
            or not isinstance(row.get("interface"), str) or not INTERFACE.fullmatch(row["interface"])
            or any(not _u64(row.get(k)) for k in FIELDS) or row["cpu_busy"] > row["cpu_total"]):
        raise ValueError("invalid telemetry sample")
    return row


def delta(previous: dict[str, Any], current: dict[str, Any]) -> dict[str, int]:
    values = {k: current[k] - previous[k] for k in FIELDS}
    if (previous["interface"] != current["interface"] or any(v < 0 for v in values.values())
            or not values["monotonic_ns"] or values["cpu_busy"] > values["cpu_total"]):
        raise ValueError("invalid counter delta")
    return values


def size(value: int) -> str:
    return f"{value / 2**30:.2f} GiB" if value >= 2**30 else f"{value / 2**20:.1f} MiB"


class Observation:
    """Host-wide counters, not Nix-only bytes. Never silently rebase a reset."""
    def __init__(self, host: str):
        self.host, self.started = host, time.monotonic()
        self.state: ObservationState = Empty(self.started)

    @property
    def invalid(self) -> bool: return isinstance(self.state, Invalid)

    @property
    def _active(self) -> Active | None:
        return self.state if isinstance(self.state, Active) else (self.state.prior if isinstance(self.state, Invalid) else None)

    @property
    def rates(self) -> tuple[float, float, float] | None: return active.rates if (active := self._active) else None

    @property
    def first(self) -> dict[str, Any] | None:
        return self.state.first if isinstance(self.state, SingleSample) else (a.first if (a := self._active) else None)

    @property
    def last(self) -> dict[str, Any] | None:
        return self.state.first if isinstance(self.state, SingleSample) else (a.last if (a := self._active) else None)

    def ingest(self, row: dict[str, Any], now: float) -> None:
        remote_time = row["monotonic_ns"] / 1e9
        offset = now - remote_time
        match self.state:
            case Invalid(): return
            case Empty(): self.state = SingleSample(row, remote_time + offset, offset)
            case SingleSample(first=prev, clock_offset=co) | Active(last=prev, clock_offset=co):
                prior = self.state if isinstance(self.state, Active) else None
                try:
                    d = delta(prev, row)
                    if d["cpu_total"] == 0:
                        raise ValueError("empty CPU interval")
                    elapsed = d["monotonic_ns"] / 1e9
                    rates = (d["rx_bytes"] * 8 / elapsed / 1e6, d["tx_bytes"] * 8 / elapsed / 1e6, 100 * d["cpu_busy"] / d["cpu_total"])
                except ValueError:
                    self.state = Invalid(prior)
                    return
                min_offset = min(co, offset)
                self.state = Active(self.state.first, row, remote_time + min_offset, min_offset, rates, max(prior.peak if prior else 0.0, rates[0]))

    def unavailable(self, now: float, disconnected: bool) -> bool:
        match self.state:
            case Invalid(): return True
            case Empty(started=t) | SingleSample(last_seen=t) | Active(last_seen=t):
                return disconnected or now - t > STALE_SECONDS

    def live(self, now: float, disconnected: bool = False) -> str:
        if self.unavailable(now, disconnected):
            return f"{self.host} host | telemetry unavailable"
        if isinstance(self.state, Active):
            rx, tx, cpu = self.state.rates
            return f"{self.host} host RX {rx:.0f} Mbps CPU {cpu:.0f}% total {size(self.state.last['rx_bytes'] - self.state.first['rx_bytes'])} TX {tx:.0f} Mbps"
        return f"{self.host} host | measuring host counters..."

    def summary(self, now: float, disconnected: bool = False) -> str:
        if (active := self._active) is None:
            return f"{self.host} host | telemetry unavailable (no complete sample interval)"
        received = active.last["rx_bytes"] - active.first["rx_bytes"]
        seconds = (active.last["monotonic_ns"] - active.first["monotonic_ns"]) / 1e9
        qualifier = "partial observation" if self.unavailable(now, disconnected) else "observed"
        return f"{self.host} host | RX {size(received)} {qualifier} over {seconds:.1f}s | avg {received * 8 / seconds / 1e6:.0f} Mbps | peak {active.peak:.0f} Mbps"


class NixHttpObservation:
    """Observed Nix HTTP response-body progress in the remote phase."""
    def __init__(self, now: float):
        self.started = self.sampled_at = now
        self.activities: dict[int, int] = {}
        self.completed: set[int] = set()
        self.total = self.sampled_bytes = 0
        self.rate: float | None = None
        self.progress_seen = self.partial = False

    def ingest_record(self, record: NixRecord | dict[str, Any] | None) -> None:
        match (parse_nix_dict(record) if isinstance(record, dict) else record):
            case BarrierRecord(action="start", id=ident, kind=k, text=text, fields=fields) if ident is not None and k == ACT_FILE_TRANSFER:
                if text and text.startswith("downloading ") and isinstance(fields, list) and fields and isinstance(fields[0], str) and fields[0].startswith(("http://", "https://")):
                    if ident in self.activities or ident in self.completed:
                        self.partial = True
                    else:
                        self.activities[ident] = 0
            case ProgressRecord(id=ident, done=done) if ident in self.activities:
                self.progress_seen = True
                if done < self.activities[ident]:
                    self.partial = True
                else:
                    self.total += done - self.activities[ident]
                    self.activities[ident] = done
            case BarrierRecord(action="result", id=ident, kind=k) if k == RES_PROGRESS and ident in self.activities:
                self.partial = True
            case BarrierRecord(action="stop", id=ident) if ident in self.activities:
                del self.activities[ident]
                self.completed.add(ident)

    def tick(self, now: float) -> None:
        if (elapsed := now - self.sampled_at) >= 1:
            self.rate = (self.total - self.sampled_bytes) * 8 / elapsed / 1e6
            self.sampled_bytes, self.sampled_at = self.total, now

    def live(self, now: float) -> str:
        self.tick(now)
        if not self.progress_seen:
            return "Nix HTTP: no progress observed"
        return f"Nix HTTP(obs) {'--' if self.rate is None else f'{self.rate:.0f}'} Mbps / {'>=' if self.partial else ''}{size(self.total)}"

    def incomplete(self, interrupted: bool) -> bool:
        return bool(self.partial or interrupted or self.activities)

    def summary(self, now: float, interrupted: bool = False) -> str:
        if not self.progress_seen:
            return "Nix HTTP (remote phase) | no progress observed"
        elapsed = max(now - self.started, 0.001)
        qualifier = "partial observation" if self.incomplete(interrupted) else "observed"
        return f"Nix HTTP (remote phase) | {size(self.total)} {qualifier} over {elapsed:.1f}s | avg {self.total * 8 / elapsed / 1e6:.0f} Mbps"


class RemoteTelemetry:
    """Optional sidecar; no terminal ownership and no blocking on remote I/O."""
    def __init__(self, destination: str, key: str, status_path: Path | None = None):
        if not DESTINATION.fullmatch(destination) or not KEY.fullmatch(key):
            raise ValueError("invalid telemetry SSH endpoint")
        ssh = shutil.which("ssh")
        self.nix, self.observation = NixHttpObservation(time.monotonic()), Observation(destination.split("@", 1)[1])
        self.directory = tempfile.TemporaryDirectory(prefix="nixfiles-telemetry-") if status_path is None else None
        self.path = Path(self.directory.name) / "status" if self.directory is not None else status_path
        self.buffer, self.process, self.disconnected = bytearray(), None, ssh is None
        self.display, self.published_at = None, None
        try:
            self.publish()
        except OSError:
            self.close()
            raise
        if ssh:
            try:
                self.process = subprocess.Popen(
                    ["sudo", "-n", "--", ssh, "-T", "-oBatchMode=yes", "-oStrictHostKeyChecking=yes",
                     "-oIdentitiesOnly=yes", "-oClearAllForwardings=yes", "-oControlMaster=no",
                     "-oControlPath=none", "-oConnectTimeout=3", "-oServerAliveInterval=3",
                     "-oServerAliveCountMax=2", "-i", key, "--", destination, COMMAND],
                    stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                )
                os.set_blocking(self.process.stdout.fileno(), False)
            except (OSError, ValueError):
                self.stop()
                self.disconnected = True

    def publish(self) -> None:
        now = time.monotonic()
        status = self.nix.live(now) + " | " + self.observation.live(now, self.disconnected)
        if status != self.display or self.published_at is None or now - self.published_at >= 1:
            pending = self.path.with_suffix(".tmp")
            pending.write_text(status + "\n", encoding="ascii")
            os.replace(pending, self.path)
            self.display, self.published_at = status, now

    def poll(self) -> None:
        try:
            if self.process is not None and not self.disconnected:
                for _ in range(4):
                    try: chunk = os.read(self.process.stdout.fileno(), 4096)
                    except BlockingIOError: break
                    if not chunk:
                        self.disconnected = True; break
                    self.buffer.extend(chunk)
                    while b"\n" in self.buffer:
                        line, _, rest = self.buffer.partition(b"\n"); self.buffer[:] = rest
                        if len(line) > 1024: raise ValueError("oversized telemetry record")
                        self.observation.ingest(decode(line), time.monotonic())
                    if len(self.buffer) > 1024: raise ValueError("oversized telemetry record")
            self.publish()
        except (OSError, ValueError, UnicodeError):
            self.disconnected = True
            try: self.publish()
            except OSError: pass

    def report(self, now: float, interrupted: bool) -> dict[str, Any]:
        host, disconnected = self.observation, self.disconnected or interrupted
        return {
            "host": host.host, "host_summary": host.summary(now, disconnected),
            "host_first_sample": host.first, "host_last_sample": host.last,
            "host_partial": host.rates is None or host.unavailable(now, disconnected),
            "nix_http_summary": self.nix.summary(now, interrupted),
            "nix_http_observed_bytes": self.nix.total if self.nix.progress_seen else None,
            "nix_http_partial": self.nix.incomplete(interrupted),
        }

    def stop(self) -> None:
        proc, self.process = self.process, None
        if proc is None: return
        try:
            proc.stdout.close()
            if proc.poll() is None:
                proc.terminate()
                try: proc.wait(timeout=0.5)
                except subprocess.TimeoutExpired: proc.kill(); proc.wait(timeout=0.5)
        except (OSError, subprocess.TimeoutExpired): pass

    def close(self) -> None:
        self.stop()
        try:
            if self.directory is not None: self.directory.cleanup()
            else: self.path.unlink(missing_ok=True); self.path.with_suffix(".tmp").unlink(missing_ok=True)
        except OSError: pass


if __name__ == "__main__":
    sys.exit(serve(sys.argv[1]) if len(sys.argv) == 2 else 2)
