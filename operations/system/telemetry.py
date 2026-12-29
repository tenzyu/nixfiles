"""Versioned, read-only host counters over the restricted builder SSH key."""
import json
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time

COMMAND = "nixfiles-build-telemetry-v1"
STALE_SECONDS = 4
FIELDS = ("monotonic_ns", "rx_bytes", "tx_bytes", "cpu_busy", "cpu_total")
INTERFACE = re.compile(r"[A-Za-z0-9_.-]{1,15}")
DESTINATION = re.compile(r"[A-Za-z0-9._-]+@[A-Za-z0-9._-]+")
KEY = re.compile(r"/root/\.ssh/[A-Za-z0-9._-]+")


def cpu_counters(line):
    # Guest ticks are already included in user/nice. I/O wait and stolen
    # hypervisor time are not CPU time executed by this host.
    fields = line.split()
    if fields[0] != "cpu" or len(fields) < 9:
        raise ValueError("invalid aggregate CPU counters")
    ticks = [int(field) for field in fields[1:9]]
    return sum(ticks[i] for i in (0, 1, 2, 5, 6)), sum(ticks)


def sample(interface):
    stats = Path("/sys/class/net") / interface / "statistics"
    busy, total = cpu_counters(Path("/proc/stat").read_text().splitlines()[0])
    return {
        "version": 1, "interface": interface, "monotonic_ns": time.monotonic_ns(),
        "rx_bytes": int((stats / "rx_bytes").read_text()),
        "tx_bytes": int((stats / "tx_bytes").read_text()),
        "cpu_busy": busy, "cpu_total": total,
    }


def serve(interface):
    if not INTERFACE.fullmatch(interface):
        return 2
    try:
        while True:
            print(json.dumps(sample(interface), separators=(",", ":")), flush=True)
            time.sleep(1)
    except (OSError, ValueError, IndexError):
        # An SSH disconnect or disappearing interface ends this read-only stream.
        return 1


def decode(line):
    row = json.loads(line)
    if not isinstance(row, dict) or type(row.get("version")) is not int or row["version"] != 1:
        raise ValueError("invalid telemetry protocol")
    if not isinstance(row.get("interface"), str) or not INTERFACE.fullmatch(row["interface"]):
        raise ValueError("invalid interface")
    if any(type(row.get(k)) is not int or not 0 <= row[k] < 2**64 for k in FIELDS):
        raise ValueError("invalid counters")
    if row["cpu_busy"] > row["cpu_total"]:
        raise ValueError("invalid CPU counters")
    return row


def delta(previous, current):
    if previous["interface"] != current["interface"]:
        raise ValueError("interface changed")
    values = {k: current[k] - previous[k] for k in FIELDS}
    if any(v < 0 for v in values.values()) or not values["monotonic_ns"]:
        raise ValueError("counter reset")
    if values["cpu_busy"] > values["cpu_total"]:
        raise ValueError("invalid CPU delta")
    return values


def size(value):
    return f"{value / 2**30:.2f} GiB" if value >= 2**30 else f"{value / 2**20:.1f} MiB"


class Observation:
    """Host-wide counters, not Nix-only bytes. Never silently rebase a reset."""
    def __init__(self, host):
        self.host = host
        self.started = time.monotonic()
        self.first = self.last = None
        self.last_seen = None
        self.clock_offset = None
        self.rates = None
        self.peak = 0.0
        self.invalid = False

    def ingest(self, row, now):
        if self.invalid:
            return
        if self.last is not None:
            try:
                d = delta(self.last, row)
                elapsed = d["monotonic_ns"] / 1e9
                if d["cpu_total"] == 0:
                    raise ValueError("empty CPU interval")
                self.rates = (d["rx_bytes"] * 8 / elapsed / 1e6,
                              d["tx_bytes"] * 8 / elapsed / 1e6,
                              100 * d["cpu_busy"] / d["cpu_total"])
                self.peak = max(self.peak, self.rates[0])
            except ValueError:
                self.invalid = True
                return
        else:
            self.first = row
        self.last = row
        remote_time = row["monotonic_ns"] / 1e9
        offset = now - remote_time
        self.clock_offset = offset if self.clock_offset is None else min(self.clock_offset, offset)
        # A buffered old sample must not become fresh just because it arrived
        # now. The minimum observed offset estimates relative delivery lag.
        self.last_seen = remote_time + self.clock_offset

    def unavailable(self, now, disconnected):
        last = self.last_seen if self.last_seen is not None else self.started
        return self.invalid or disconnected or now - last > STALE_SECONDS

    def live(self, now, disconnected=False):
        name = f"{self.host} host"
        if self.unavailable(now, disconnected):
            return f"{name} | telemetry unavailable"
        if self.rates is None:
            return f"{name} | measuring host counters..."
        rx, tx, cpu = self.rates
        received = self.last["rx_bytes"] - self.first["rx_bytes"]
        return (f"{self.host} host RX {rx:.0f} Mbps CPU {cpu:.0f}%"
                f" total {size(received)} TX {tx:.0f} Mbps")

    def summary(self, now, disconnected=False):
        if self.rates is None:
            return f"{self.host} host | telemetry unavailable (no complete sample interval)"
        received = self.last["rx_bytes"] - self.first["rx_bytes"]
        seconds = (self.last["monotonic_ns"] - self.first["monotonic_ns"]) / 1e9
        qualifier = "partial observation" if self.unavailable(now, disconnected) else "observed"
        return (f"{self.host} host | RX {size(received)} {qualifier} over {seconds:.1f}s"
                f" | avg {received * 8 / seconds / 1e6:.0f} Mbps"
                f" | peak {self.peak:.0f} Mbps")


class NixHttpObservation:
    """Observed Nix HTTP response-body progress in the remote phase.

    Native activity IDs, not Store Path sizes, are the accounting keys.
    Nix does not carry host provenance on each FileTransfer event. The
    stream belongs to the operation, not necessarily to a single machine.
    Retries can reset progress on an existing activity; retain the high
    water mark and flag an incomplete observation rather than inventing
    bytes. This is not a NIC counter or exact wire accounting.
    """
    def __init__(self, now):
        self.started = self.sampled_at = now
        self.activities = {}
        self.completed = set()
        self.total = self.sampled_bytes = 0
        self.rate = None
        self.progress_seen = False
        self.partial = False

    def ingest(self, line):
        if not line.startswith(b"@nix "):
            return
        try:
            record = json.loads(line[5:])
        except (ValueError, UnicodeError, RecursionError):
            return
        self.ingest_record(record)

    def ingest_record(self, record):
        if not isinstance(record, dict):
            return
        ident = record.get("id")
        if type(ident) is not int or not 0 <= ident < 2**64:
            return
        action, kind = record.get("action"), record.get("type")
        if action == "start" and kind == 101:  # actFileTransfer
            text, fields = record.get("text"), record.get("fields")
            if (not isinstance(text, str) or not text.startswith("downloading ")
                    or not isinstance(fields, list) or not fields
                    or not isinstance(fields[0], str)
                    or not fields[0].startswith(("http://", "https://"))):
                return
            if ident in self.activities or ident in self.completed:
                self.partial = True
                return
            self.activities[ident] = 0
        elif action == "result" and kind == 105 and ident in self.activities:  # resProgress
            fields = record.get("fields")
            if (not isinstance(fields, list) or not fields
                    or type(fields[0]) is not int or not 0 <= fields[0] < 2**64):
                self.partial = True
                return
            done, previous = fields[0], self.activities[ident]
            self.progress_seen = True
            if done < previous:
                self.partial = True
                return
            self.total += done - previous
            self.activities[ident] = done
        elif action == "stop" and ident in self.activities:
            del self.activities[ident]
            self.completed.add(ident)

    def tick(self, now):
        elapsed = now - self.sampled_at
        if elapsed >= 1:
            self.rate = (self.total - self.sampled_bytes) * 8 / elapsed / 1e6
            self.sampled_bytes, self.sampled_at = self.total, now

    def live(self, now):
        self.tick(now)
        if not self.progress_seen:
            return "Nix HTTP: no progress observed"
        rate = "--" if self.rate is None else f"{self.rate:.0f}"
        qualifier = ">=" if self.partial else ""
        return f"Nix HTTP(obs) {rate} Mbps / {qualifier}{size(self.total)}"

    def incomplete(self, interrupted):
        return bool(self.partial or interrupted or self.activities)

    def summary(self, now, interrupted=False):
        if not self.progress_seen:
            return "Nix HTTP (remote phase) | no progress observed"
        elapsed = max(now - self.started, 0.001)
        qualifier = "partial observation" if self.incomplete(interrupted) else "observed"
        return (f"Nix HTTP (remote phase) | {size(self.total)} {qualifier}"
                f" over {elapsed:.1f}s | avg {self.total * 8 / elapsed / 1e6:.0f} Mbps")


class RemoteTelemetry:
    """Optional sidecar; no terminal ownership and no blocking on remote I/O."""
    def __init__(self, destination, key, status_path=None):
        if not DESTINATION.fullmatch(destination) or not KEY.fullmatch(key):
            raise ValueError("invalid telemetry SSH endpoint")
        ssh = shutil.which("ssh")
        self.nix = NixHttpObservation(time.monotonic())
        self.observation = Observation(destination.split("@", 1)[1])
        self.directory = tempfile.TemporaryDirectory(prefix="nixfiles-telemetry-") if status_path is None else None
        self.path = Path(self.directory.name) / "status" if self.directory is not None else status_path
        self.buffer = bytearray()
        self.process = None
        self.disconnected = ssh is None
        self.display = None
        self.published_at = None
        try:
            self.publish()
        except OSError:
            self.close()
            raise
        if not ssh:
            return
        try:
            self.process = subprocess.Popen(
                ["sudo", "-n", "--", ssh, "-T", "-oBatchMode=yes",
                 "-oStrictHostKeyChecking=yes", "-oIdentitiesOnly=yes",
                 "-oClearAllForwardings=yes", "-oControlMaster=no", "-oControlPath=none",
                 "-oConnectTimeout=3", "-oServerAliveInterval=3", "-oServerAliveCountMax=2",
                 "-i", key, "--", destination, COMMAND],
                stdin=subprocess.DEVNULL, stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
            )
            os.set_blocking(self.process.stdout.fileno(), False)
        except (OSError, ValueError):
            self.stop()
            self.disconnected = True

    def publish(self):
        now = time.monotonic()
        status = self.nix.live(now) + " | " + self.observation.live(now, self.disconnected)
        # Heartbeat even when all values round to the same display string.
        # ROM independently expires this snapshot using its modification time.
        if status != self.display or self.published_at is None or now - self.published_at >= 1:
            pending = self.path.with_suffix(".tmp")
            pending.write_text(status + "\n", encoding="ascii")
            os.replace(pending, self.path)
            self.display = status
            self.published_at = now

    def poll(self):
        try:
            if self.process is not None and not self.disconnected:
                # Bound work per event-loop iteration, even on a faulty peer.
                for _ in range(4):
                    try:
                        chunk = os.read(self.process.stdout.fileno(), 4096)
                    except BlockingIOError:
                        break
                    if not chunk:
                        self.disconnected = True
                        break
                    self.buffer.extend(chunk)
                    while b"\n" in self.buffer:
                        line, _, rest = self.buffer.partition(b"\n")
                        self.buffer[:] = rest
                        if len(line) > 1024:
                            raise ValueError("oversized telemetry record")
                        self.observation.ingest(decode(line), time.monotonic())
                    if len(self.buffer) > 1024:
                        raise ValueError("oversized telemetry record")
            self.publish()
        except (OSError, ValueError, UnicodeError):
            self.disconnected = True
            try:
                self.publish()
            except OSError:
                pass

    def report(self, now, interrupted):
        host = self.observation
        disconnected = self.disconnected or interrupted
        return {
            "host": host.host,
            "host_summary": host.summary(now, disconnected),
            "host_first_sample": host.first,
            "host_last_sample": host.last,
            "host_partial": host.rates is None or host.unavailable(now, disconnected),
            "nix_http_summary": self.nix.summary(now, interrupted),
            "nix_http_observed_bytes": self.nix.total if self.nix.progress_seen else None,
            "nix_http_partial": self.nix.incomplete(interrupted),
        }

    def stop(self):
        proc, self.process = self.process, None
        if proc is not None:
            try:
                proc.stdout.close()
                if proc.poll() is None:
                    proc.terminate()
                    try:
                        proc.wait(timeout=0.5)
                    except subprocess.TimeoutExpired:
                        proc.kill()
                        proc.wait(timeout=0.5)
            except (OSError, subprocess.TimeoutExpired):
                pass

    def close(self):
        self.stop()
        try:
            if self.directory is not None:
                self.directory.cleanup()
            else:
                self.path.unlink(missing_ok=True)
                self.path.with_suffix(".tmp").unlink(missing_ok=True)
        except OSError:
            pass


if __name__ == "__main__":
    sys.exit(serve(sys.argv[1]) if len(sys.argv) == 2 else 2)
