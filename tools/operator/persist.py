"""Inspect the running system's Preservation paths and retained generations."""

import argparse
from dataclasses import dataclass
import json
from pathlib import Path
import re
import shutil
import stat
import subprocess
import sys


ROOT = Path("/persist")
PROFILES = Path("/nix/var/nix/profiles")
CURRENT = Path("/run/current-system")
BOOTED = Path("/run/booted-system")


def claims(system):
    manifest = system / "etc/preservation.json"
    result = {}
    for row in json.loads(manifest.read_text()):
        name = row["path"]
        path = Path(name)
        if path.anchor != "/" or ".." in path.parts or str(path) != name or name == "/":
            raise ValueError(f"Invalid claim in {manifest}")
        result[ROOT / path.relative_to("/")] = row["owner"]
    if not result:
        raise ValueError(f"Empty inventory in {manifest}")
    return result


def retained(profiles, current):
    owners = {}
    unknown = []
    for link in sorted(profiles.glob("system-*-link")):
        generation = link.resolve(strict=True)
        for system in [generation, *sorted((generation / "specialisation").glob("*"))]:
            if system.resolve(strict=True) == current:
                continue
            if (system / "etc/preservation.json").exists():
                for path, owner in claims(system).items():
                    owners.setdefault(path, set()).add(f"{owner}@{link.name.split('-')[1]}")
            elif (system / "etc/neko5-state-layout").exists():
                unknown.append(link.name)
    return owners, sorted(set(unknown))


def mount_paths():
    def decode(value):
        return Path(re.sub(r"\\([0-7]{3})", lambda m: chr(int(m[1], 8)), value))

    rows = [line.split() for line in Path("/proc/self/mountinfo").read_text().splitlines()]
    mounts = [r for r in rows if decode(r[4]) == ROOT]
    backing = Path("/@persist")
    if len(mounts) != 1 or decode(mounts[0][3]) != backing:
        raise ValueError("Expected @persist mounted at /persist")
    device = mounts[0][2]
    paths = set()
    for row in rows:
        source, target = decode(row[3]), decode(row[4])
        if ROOT in target.parents:
            paths.add(target)
        if row[2] == device and backing in source.parents:
            paths.add(ROOT / source.relative_to(backing))
    return paths


def inventory(root, active, history, mounts, parents):
    for item in sorted(root.iterdir()):
        mode = item.lstat().st_mode
        if stat.S_ISLNK(mode) or not item.as_posix().isprintable():
            yield item, "blocked", "link or unusual name"
        elif item in active:
            yield item, "active", active[item]
        elif item in history:
            yield item, "retained", ", ".join(sorted(history[item]))
            for path, owner in active.items():
                if item in path.parents and path.exists():
                    yield path, "active", owner
        elif item in mounts:
            yield item, "blocked", "mounted"
        elif item in parents and not stat.S_ISDIR(mode):
            yield item, "blocked", "expected a directory"
        elif item not in parents and any(item in mount.parents for mount in mounts):
            yield item, "blocked", "contains a mount"
        elif item in parents or (
            stat.S_ISDIR(mode)
            and (root == ROOT or ROOT / "root" in item.parents)
            and any(item.iterdir())
        ):
            yield from inventory(item, active, history, mounts, parents)
        else:
            yield item, "unclaimed", "-"


@dataclass
class Inventory:
    current: Path
    rows: list[tuple[Path, str, str]]
    unknown: list[str]

    def target(self, path):
        if self.unknown or any(status in ("missing", "blocked") for _, status, _ in self.rows):
            raise ValueError("Resolve blocked paths or incomplete generation inventories before cleanup")
        if not any(p == path and status == "unclaimed" for p, status, _ in self.rows):
            raise ValueError("Choose one exact unclaimed path from the report")
        for link in [CURRENT, BOOTED, PROFILES / "system"]:
            if link.resolve(strict=True) != self.current:
                raise ValueError("Booted, running and next system must agree")
        info = path.lstat()
        return self.current, info.st_dev, info.st_ino, info.st_ctime_ns


def snapshot():
    current = CURRENT.resolve(strict=True)
    active = claims(current)
    history, unknown = retained(PROFILES, current)
    mounts = mount_paths()
    parents = {parent for path in active | history for parent in path.parents}
    rows = list(inventory(ROOT, active, history, mounts, parents))
    for path in active.keys() - {p for p, _, _ in rows}:
        rows.append((path, "missing", active[path]))
    return Inventory(current, sorted(rows), unknown)


def main():
    parser = argparse.ArgumentParser(prog="persist", description=__doc__)
    parser.add_argument("--remove", type=Path, metavar="/persist/PATH")
    path = parser.parse_args().remove
    report = snapshot()
    print(f"{'STATUS':12} {'OWNER':24} PATH")
    for item, status, owner in report.rows:
        size = ""
        if status == "unclaimed":
            size = "  " + subprocess.check_output(
                ["du", "-shx", "--", item], text=True).split()[0]
        print(f"{status:12} {owner:24} {str(item)!r}{size}")
    if report.unknown:
        print("Cleanup blocked by generations without an inventory:", ", ".join(report.unknown))
    if path is None:
        if not any(status == "unclaimed" for _, status, _ in report.rows):
            print("No unclaimed paths.")
        elif not report.unknown:
            print("Review each unclaimed path before running just persist-clean /persist/PATH")
        return
    target = report.target(path)
    if not sys.stdin.isatty() or input(f"Type DELETE {path} to permanently remove it: ") != f"DELETE {path}":
        raise ValueError("Cancelled")
    if snapshot().target(path) != target:
        raise ValueError("Target changed during confirmation")
    if path.is_dir():
        shutil.rmtree(path)
    else:
        path.unlink()
    print(f"Removed {path}")


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError, EOFError) as error:
        sys.exit(str(error))
