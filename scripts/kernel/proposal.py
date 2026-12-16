"""Merge private observations into the public module list and check boot regressions."""
import argparse
from collections import Counter
import json
from pathlib import Path
import re
import subprocess
import sys

MANIFEST = Path("modules/00-hosts/neko5/neko5.modules")


def read(path):
    data = json.loads(path.read_text())
    if data.get("schema") != 1 or data.get("read_errors") != 0 or not data.get("loaded"):
        raise ValueError(f"Incomplete scan: {path}")
    if not re.fullmatch("[a-f0-9]{64}", data["module_index_sha256"]):
        raise ValueError("Invalid module index digest")
    return data


def observed(data):
    names = set(data["loaded"]) | set(data.get("history", []))
    names.update(row["bound"] for row in data["aliases"] if row["bound"])
    # Bound built-ins can have no .ko name. Keep those in the binding check.
    unknown = set(data["unknown"])
    if unknown.intersection(data["loaded"] + data.get("history", [])):
        raise ValueError("Resolve unknown loaded or historical modules before merging")
    names.update(set(data["observed_closure"]) - unknown)
    names.difference_update(unknown)
    if any(not re.fullmatch("[A-Za-z0-9_]+", m) for m in names):
        raise ValueError("Invalid module name")
    return names


def bindings(data):
    return Counter((bus, tuple(d["ids"]), driver)
                   for bus in ("pci", "usb") for d in data[bus] for driver in d["drivers"])


def config_diff():
    kernel = ".#nixosConfigurations.neko5.config.boot.kernelPackages.kernel"
    def build(attr):
        return Path(subprocess.check_output([
            "nix", "build", "--no-link", "--print-out-paths", "--no-update-lock-file",
            "--no-write-lock-file", kernel + "." + attr], text=True).strip())

    def symbols(path):
        return dict(line.split("=", 1) for line in path.read_text().splitlines()
                    if line.startswith("CONFIG_") and "=" in line)

    after = symbols(build("configfile"))
    before = symbols(build("unfiltered"))
    required = build("requirements")
    print("Required modules:", required)
    print("Module settings:", list(before.values()).count("m"), "->", list(after.values()).count("m"))
    for key in sorted(before.keys() | after.keys()):
        old, new = before.get(key, "n"), after.get(key, "n")
        if old != new:
            print(key, old, "->", new)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("mode", choices=["plan", "merge", "verify", "config"])
    parser.add_argument("reports", nargs="*", type=Path)
    parser.add_argument("--expected")
    args = parser.parse_args()
    if args.mode == "config":
        return config_diff()
    if not args.reports:
        parser.error("At least one scan is required")
    scans = list(map(read, args.reports))
    if args.mode == "verify":
        if len(scans) != 2 or not args.expected:
            parser.error("verify requires BEFORE AFTER --expected KERNEL_STORE_PATH")
        before, after = scans
        lost = list((bindings(before) - bindings(after)).elements())
        missing = sorted(set(before["loaded"]) - set(after["loaded"]))
        boot = after["booted_kernel"] == Path(args.expected).name
        print(json.dumps(dict(expected_boot=boot, missing_bindings=lost, missing_loaded=missing)))
        return int(not boot or bool(lost or missing))
    previous = set(MANIFEST.read_text().split())
    keep = previous.union(*(observed(data) for data in scans))
    aliases = set().union(*(data["alias_only_closure"] for data in scans)) - keep
    for data in scans:
        print(data["booted_kernel"], data["module_index_sha256"], file=sys.stderr)
    print("Added from observation:", sorted(keep - previous), file=sys.stderr)
    print("Alias-only, review separately:", sorted(aliases), file=sys.stderr)
    if args.mode == "merge" and keep != previous:
        MANIFEST.write_text("".join(m + "\n" for m in sorted(keep)))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
