"""Report device IDs and drivers without serial numbers, mount paths or UUIDs."""
import argparse
import json
import platform
from pathlib import Path


def devices(bus, fields):
    for dev in sorted(Path("/sys/bus", bus, "devices").glob("*")):
        try:
            ids = [(dev / key).read_text().strip() for key in fields]
            driver = dev / "driver"
            if bus == "usb":
                interfaces = sorted(dev.glob("*:*/driver"))
            else:
                interfaces = [driver] if driver.exists() else []
            yield {"ids": ids, "drivers": sorted({d.resolve().name for d in interfaces}),
                   "modules": sorted({(d / "module").resolve().name for d in interfaces
                                      if (d / "module").exists()})}
        except FileNotFoundError:
            continue


def inventory():
    return {
        "kernel": platform.release(),
        "pci": list(devices("pci", ["vendor", "device", "class"])),
        "usb": list(devices("usb", ["idVendor", "idProduct"])),
        "loaded": sorted(line.split()[0] for line in Path("/proc/modules").read_text().splitlines()),
        "filesystems": sorted({line.split()[2] for line in Path("/proc/mounts").read_text().splitlines()}),
    }


def read_snapshot(path):
    data = path.read_text()
    if path.suffix == ".modules":
        return {"loaded": data.split()}
    return json.loads(data)


def missing_modules(tree, snapshots):
    def name(path):
        return Path(path).name.split(".ko")[0].replace("-", "_")

    available = {name(p) for p in tree.glob("kernel/**/*.ko*")}
    available.update(name(p) for p in (tree / "modules.builtin").read_text().splitlines())
    required = {module for snapshot in snapshots for module in snapshot["loaded"]}
    return sorted(required - available)


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--compare", type=Path, metavar="MODULE_VERSION_DIR")
    parser.add_argument("snapshots", type=Path, nargs="*")
    args = parser.parse_args()
    if args.compare and args.snapshots:
        missing = missing_modules(args.compare, [read_snapshot(p) for p in args.snapshots])
        print(json.dumps({"missing": missing}))
        raise SystemExit(bool(missing))
    if args.compare or args.snapshots:
        parser.error("--compare requires at least one snapshot")
    print(json.dumps(inventory(), indent=2))
