"""Temporarily replace the neko5 PM QoS request without changing system configuration."""
import argparse
import platform
import signal
import struct
import subprocess


def hold(us):
    if platform.node() != "neko5":
        raise SystemExit("Requires neko5")
    service = "neko5-cpu-latency.service"
    subprocess.run(["systemctl", "is-active", "--quiet", service], check=True)
    with open("/dev/cpu_dma_latency", "r+b", buffering=0) as qos:
        qos.write(struct.pack("=i", us))
        try:
            subprocess.run(["systemctl", "stop", service], check=True)
            effective, = struct.unpack("=i", qos.read(4))
            print(f"Requested {us} us, effective {effective} us. Ctrl-C restores the service.")
            signal.pause()
        finally:
            subprocess.run(["systemctl", "start", service], check=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("us", type=int, choices=(5, 20, 100, 2000))
    args = parser.parse_args()
    signal.signal(signal.SIGTERM, signal.default_int_handler)
    signal.signal(signal.SIGHUP, signal.default_int_handler)
    try:
        hold(args.us)
    except KeyboardInterrupt:
        pass
