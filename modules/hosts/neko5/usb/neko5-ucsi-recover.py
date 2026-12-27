"""Bounded recovery of neko5's observed UCSI initialization failure."""
import argparse
import fcntl
import json
import os
from pathlib import Path
import subprocess
import sys
import time

DEVICE = "USBC000:00"
DRIVER = Path("/sys/bus/platform/drivers/ucsi_acpi")
PLATFORM = Path("/sys/bus/platform/devices") / DEVICE
FAILURE = f"ucsi_acpi {DEVICE}: error -EBUSY: PPM init failed"
PREFIX = f"^ucsi_acpi {DEVICE}: .*PPM init failed"
MAX_REBINDS = 2
WAIT_SECONDS = 30


class Kernel:
    def ready(self):
        return any(p.is_dir() and p.name[4:].isdigit()
                   for p in (PLATFORM / "typec").glob("port[0-9]*"))

    def bound(self):
        try:
            return (PLATFORM / "driver").resolve(strict=True) == DRIVER.resolve(strict=True)
        except FileNotFoundError:
            return False

    def failure(self):
        result = subprocess.run(
            ["journalctl", "-k", "-b", "--no-pager", "-o", "json",
             "--grep", PREFIX, "-n", "1"],
            text=True, capture_output=True, check=False,
        )
        if result.returncode not in (0, 1) or result.stderr.strip():
            raise RuntimeError("cannot inspect current-boot UCSI journal: " + result.stderr.strip())
        if not result.stdout.strip():
            return None
        record = json.loads(result.stdout.splitlines()[-1])
        return record["__CURSOR"], record["MESSAGE"]

    def rebind(self):
        if self.ready() or not self.bound():
            raise RuntimeError("UCSI state changed before rebind; refusing")
        (DRIVER / "unbind").write_text(DEVICE + "\n")
        try:
            time.sleep(1)
        finally:
            (DRIVER / "bind").write_text(DEVICE + "\n")

    def wait(self, previous):
        deadline = time.monotonic() + WAIT_SECONDS
        ready_since = None
        while time.monotonic() < deadline:
            if self.ready():
                now = time.monotonic()
                if ready_since is None:
                    ready_since = now
                elif now - ready_since >= 2:
                    return "ready", None
            else:
                ready_since = None
                failure = self.failure()
                if failure is not None and failure[0] != previous and self.bound():
                    if failure[1] == FAILURE:
                        return "busy", failure[0]
                    return "other", failure[0]
            time.sleep(0.5)
        return "unknown", None


def recover(kernel):
    # A visible connector may still be initializing. Never disrupt it.
    if kernel.ready():
        print("UCSI connector present; no action")
        return 0
    state, cursor = kernel.wait(None)
    for attempt in range(1, MAX_REBINDS + 1):
        if state == "ready":
            print("UCSI connector registered; recovery complete")
            return 0
        if state != "busy":
            print(f"UCSI state {state}; no further rebind", file=sys.stderr)
            return 1
        if kernel.ready():
            print("UCSI connector present; no action")
            return 0
        print(f"Confirmed UCSI EBUSY; rebind {attempt}/{MAX_REBINDS}", flush=True)
        kernel.rebind()
        state, cursor = kernel.wait(cursor)
    if state == "ready":
        print("UCSI connector registered; recovery complete")
        return 0
    print(f"UCSI recovery exhausted ({state}); no further rebind", file=sys.stderr)
    return 1


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group(required=True)
    mode.add_argument("--check", action="store_true", help="read-only connector inventory")
    mode.add_argument("--usb-c-disconnected", action="store_true",
                      help="confirm all USB-C cables are disconnected before recovery")
    mode.add_argument("--boot-policy", action="store_true",
                      help="explicit host opt-in: USB-C PD/video unused; interruption acceptable")
    args = parser.parse_args()
    kernel = Kernel()
    if args.check:
        if kernel.ready():
            print("UCSI connector registered")
            return 0
        print("UCSI connector absent", file=sys.stderr)
        return 1
    if os.geteuid() != 0:
        parser.error("recovery requires root")
    try:
        with open("/run/lock/neko5-ucsi-recover.lock", "a", encoding="utf-8") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            return recover(kernel)
    except (OSError, RuntimeError, ValueError, KeyError) as exc:
        print(f"UCSI recovery stopped: {exc}; check driver binding or reboot", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
