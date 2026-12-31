import fcntl
import json
import os
from pathlib import Path
import re
import stat
import subprocess
import sys
import tempfile


LEGACY = re.compile(r"/nix/store/[0-9a-z]{32}-home-manager-files")


def absolute(value):
    path = Path(value)
    if not path.is_absolute() or path == Path("/") or ".." in path.parts:
        raise ValueError(f"invalid absolute profile path: {value}")
    return path


def mode(path):
    try:
        return path.lstat().st_mode
    except FileNotFoundError:
        return 0


def link_at(path):
    return os.readlink(path) if stat.S_ISLNK(mode(path)) else None


def check_directory(path):
    for parent in reversed((path, *path.parents)):
        kind = mode(parent)
        if kind and not stat.S_ISDIR(kind):
            raise ValueError(f"expected a directory, found an existing entry: {parent}")


def load(path):
    with path.open() as stream:
        return json.load(stream)


def record(path, value):
    with tempfile.NamedTemporaryFile(mode="w", dir=path.parent, delete=False) as stream:
        temporary = Path(stream.name)
        try:
            json.dump(value, stream, sort_keys=True)
            stream.flush()
            os.fsync(stream.fileno())
            temporary.replace(path)
        finally:
            temporary.unlink(missing_ok=True)


def source_files(source):
    for entry in sorted(source.iterdir()):
        if stat.S_ISDIR(mode(entry)):
            yield from source_files(entry)
        else:
            yield entry


def collect(entries):
    links = {}
    for entry in entries:
        target, source = map(absolute, (entry["path"], entry["source"]))
        if entry["recursive"] and not source.is_dir():
            raise ValueError(f"recursive profile source is not a directory: {source}")
        pairs = (
            ((target / item.relative_to(source), item) for item in source_files(source))
            if entry["recursive"]
            else [(target, source)]
        )
        for path, item in pairs:
            if path in links:
                raise ValueError(f"duplicate profile destination: {path}")
            links[path] = str(item)
    return links


def legacy_root(home, path, current):
    if current and path.is_relative_to(home):
        relative = str(path.relative_to(home))
        root = current.removesuffix("/" + relative)
        if LEGACY.fullmatch(root):
            return Path(root)
    return None


def legacy_links(home, roots):
    for root in roots:
        if not stat.S_ISDIR(mode(root)):
            continue
        for source in source_files(root):
            relative = source.relative_to(root)
            path = home / relative
            try:
                check_directory(path.parent)
            except ValueError:
                continue
            if link_at(path) == str(source):
                yield path, str(source)


def reconcile(systemctl, old_units, units):
    runtime = f"/run/user/{os.getuid()}"
    if not systemctl or not stat.S_ISSOCK(mode(Path(runtime) / "systemd/private")):
        return
    env = dict(os.environ, XDG_RUNTIME_DIR=runtime, DBUS_SESSION_BUS_ADDRESS=f"unix:path={runtime}/bus")

    def run(*args, check=True):
        return subprocess.run([systemctl, "--user", *args], env=env, check=check).returncode

    run("daemon-reload")
    for name in old_units.keys() - units.keys():
        run("--no-block", "stop", name, check=False)
    for name, unit in units.items():
        if old_units.get(name) == unit:
            continue
        if run("is-active", "--quiet", name, check=False) == 0:
            run("--no-block", "try-restart", name)
        elif any(run("is-active", "--quiet", target, check=False) == 0 for target in unit["targets"]):
            run("--no-block", "start", name)


def apply(manifest, state, systemctl):
    home = absolute(manifest["home"])
    links = collect(manifest["files"])
    directories = {absolute(path) for path in manifest["directories"]}
    units = manifest["units"]
    previous = load(state) if state.exists() else {"links": {}, "units": {}}
    pending_path = state.with_name("pending.json")
    pending = load(pending_path) if pending_path.exists() else {}
    owned = {absolute(path): set(sources) for path, sources in pending.items()}
    for path, source in previous["links"].items():
        owned.setdefault(absolute(path), set()).add(source)

    blocked_dirs = directories | {path.parent for path in links}
    for path in blocked_dirs:
        if any(parent in links for parent in (path, *path.parents)):
            raise ValueError(f"profile link overlaps a required directory: {path}")
        check_directory(path)

    roots = set()
    for path, source in links.items():
        current = link_at(path)
        legacy = legacy_root(home, path, current)
        if legacy:
            roots.add(legacy)
        elif mode(path) and current != source and current not in owned.get(path, ()):
            raise ValueError(f"refusing to replace an existing entry: {path}")

    for path, source in legacy_links(home, roots):
        owned.setdefault(path, set()).add(source)

    # Journal both generations before changing links so interrupted runs are retryable.
    for path, source in links.items():
        owned.setdefault(path, set()).add(source)
    record(pending_path, {str(path): sorted(sources) for path, sources in owned.items()})

    for path in sorted(directories):
        path.mkdir(parents=True, exist_ok=True)
    for path, source in links.items():
        path.parent.mkdir(parents=True, exist_ok=True)
        current = link_at(path)
        if current == source:
            continue
        if not mode(path):
            path.symlink_to(source)
            continue
        if current not in owned[path] and not legacy_root(home, path, current):
            raise ValueError(f"destination changed during profile application: {path}")
        with tempfile.TemporaryDirectory(dir=path.parent) as directory:
            temporary = Path(directory) / "link"
            temporary.symlink_to(source)
            temporary.replace(path)

    for path in owned.keys() - links.keys():
        try:
            check_directory(path.parent)
        except ValueError:
            continue
        if link_at(path) in owned[path]:
            path.unlink()

    current = {
        "links": {str(path): source for path, source in links.items()},
        "units": units,
        "managerEnvironment": manifest.get("managerEnvironment"),
    }
    if current != previous:
        reconcile(systemctl, previous["units"], units)
    record(state, current)
    pending_path.unlink()


def main():
    manifest = load(Path(sys.argv[1]))
    home = absolute(manifest["home"])
    if home != Path(os.environ["HOME"]):
        raise ValueError(f"profile home disagrees with the account home: {home}")
    check_directory(home)
    if not home.is_dir():
        raise ValueError(f"account home is unavailable: {home}")
    directory = absolute(manifest["stateDirectory"])
    check_directory(directory)
    directory.mkdir(parents=True, exist_ok=True)
    fd = os.open(directory / "lock", os.O_CREAT | os.O_NOFOLLOW | os.O_RDWR, 0o600)
    with os.fdopen(fd, "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        apply(manifest, directory / "current.json", sys.argv[2] if len(sys.argv) > 2 else None)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Native profile: {error}")
