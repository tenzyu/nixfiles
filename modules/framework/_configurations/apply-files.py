import argparse
import fcntl
import json
import os
from pathlib import Path
import re
import shlex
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
            directory = os.open(path.parent, os.O_RDONLY | os.O_DIRECTORY)
            try:
                os.fsync(directory)
            finally:
                os.close(directory)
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


def manager_state(units, environment, links):
    # The former manifest stored the environment generator's printf commands.
    # Decode the static assignments on migration without evaluating shell code.
    if isinstance(environment, str):
        assignments = []
        for line in environment.split("\n") if environment else []:
            words = shlex.split(line)
            if words[:2] != ["printf", "%s\\n"] or len(words) != 3 or "=" not in words[2]:
                raise ValueError("invalid legacy user manager environment")
            assignments.append(words[2].split("=", 1))
        environment = dict(assignments)
    unit_links = {(Path(path).name, source): str(path) for path, source in links.items()}
    return {
        "units": {
            name: dict(unit, link=unit_links.get((name, unit["source"])))
            for name, unit in units.items()
        },
        "managerEnvironment": environment or {},
    }


def manager_runtime():
    return Path(f"/run/user/{os.getuid()}")


def owns_fragment(fragment, units, *, removed=False):
    if not fragment:
        return False
    path = absolute(fragment)
    resolved = path.resolve()
    for unit in units:
        if str(resolved) == unit["source"]:
            return True
        link = unit["link"]
        if removed and link and not mode(Path(link)) and Path(link) in (path, resolved):
            # The manager can still have the retired fragment loaded after we unlink it.
            return True
    return False


def reconcile(systemctl, previous, desired, pending, save):
    runtime = manager_runtime()
    if not systemctl or not stat.S_ISSOCK(mode(runtime / "systemd/private")):
        return False
    env = dict(os.environ, XDG_RUNTIME_DIR=str(runtime), DBUS_SESSION_BUS_ADDRESS=f"unix:path={runtime}/bus")
    old_units, units = previous["units"], desired["units"]
    old_env, new_env = previous["managerEnvironment"], desired["managerEnvironment"]
    attempted = pending["attempted"]
    attempted_units = attempted["units"]

    def run(*args, **kwargs):
        return subprocess.run([systemctl, "--user", *args], env=env, text=True, **kwargs)

    def active(name):
        result = run("is-active", "--quiet", "--", name)
        # systemctl reserves 3 for inactive and 4 for an unknown unit.
        if result.returncode not in (0, 3, 4):
            result.check_returncode()
        return result.returncode == 0

    def fragment(name):
        return run("show", "--property=FragmentPath", "--value", "--", name, check=True,
                   stdout=subprocess.PIPE).stdout.strip()

    def remember(name, unit, was_active):
        claims = attempted_units.setdefault(name, [])
        changed = False
        if unit not in claims:
            claims.append(unit)
            changed = True
        if was_active and name not in attempted["active"]:
            attempted["active"].append(name)
            changed = True
        if changed:
            save()

    # Stop only still-loaded profile fragments before reloading unit lookup,
    # which can reveal a native unit with the same name.
    for name in sorted((old_units.keys() | attempted_units.keys()) - units.keys()):
        claims = attempted_units.get(name, []) + ([old_units[name]] if name in old_units else [])
        if owns_fragment(fragment(name), claims, removed=True):
            remember(name, claims[0], active(name))
            run("stop", "--", name, check=True)

    env_attempts = set(attempted["environment"])
    changed_env = {
        key for key in old_env.keys() | new_env.keys() | env_attempts
        if old_env.get(key) != new_env.get(key) or key in env_attempts
    }
    if changed_env:
        attempted["environment"] = sorted(changed_env)
        save()
    run("daemon-reload", check=True)
    if changed_env:
        removed = sorted(changed_env - new_env.keys())
        if removed:
            run("unset-environment", *removed, check=True)
        updates = [f"{key}={new_env[key]}" for key in sorted(changed_env & new_env.keys())]
        if updates:
            run("set-environment", *updates, check=True)

    for name, unit in units.items():
        old = old_units.get(name)
        claims = attempted_units.get(name, []) + ([old] if old else [])
        was_active = name in attempted["active"]
        if old == unit and name not in attempted_units:
            continue
        running = active(name)
        new_targets = set(unit["targets"]) - set(old["targets"] if old else [])
        if running and (was_active or any(claim != unit for claim in claims)):
            action = "try-restart"
        elif not running and (was_active or any(active(target) for target in sorted(new_targets))):
            action = "start"
        else:
            continue
        if not owns_fragment(fragment(name), [unit]):
            raise ValueError(f"user manager did not load the profile fragment: {name}")
        remember(name, unit, running)
        run(action, "--", name, check=True)
    return True


def load_current(state):
    previous = load(state) if state.exists() else {"links": {}}
    if "manager" not in previous:
        previous = {
            "links": previous["links"],
            "manager": manager_state(previous.get("units", {}), previous.get("managerEnvironment"), previous["links"]),
        }
    return previous


def load_pending(path):
    pending = load(path) if path.exists() else {}
    if "attempted" not in pending:
        # Old journals were a flat mapping of link paths to possible sources.
        pending = {"attempted": {"units": {}, "environment": [], "active": []}, "links": pending}
    return pending


def reconcile_pending(state, systemctl):
    path = state.with_name("pending.json")
    pending = load_pending(path)
    if "manager" not in pending:
        return
    current = load_current(state)
    desired = pending["manager"]
    if current["manager"] != desired or any(pending["attempted"].values()):
        if not reconcile(systemctl, current["manager"], desired, pending, lambda: record(path, pending)):
            return
        current["manager"] = desired
        record(state, current)
    path.unlink()


def apply(manifest, state, systemctl):
    home = absolute(manifest["home"])
    links = collect(manifest["files"])
    directories = {absolute(path) for path in manifest["directories"]}
    previous = load_current(state)
    pending_path = state.with_name("pending.json")
    pending = load_pending(pending_path)
    owned = {absolute(path): set(sources) for path, sources in pending.get("links", {}).items()}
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
    pending.pop("manager", None)
    pending["links"] = {str(path): sorted(sources) for path, sources in owned.items()}
    record(pending_path, pending)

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

    previous["links"] = {str(path): source for path, source in links.items()}
    record(state, previous)
    del pending["links"]
    pending["manager"] = manager_state(manifest["units"], manifest.get("managerEnvironment"), links)
    record(pending_path, pending)
    reconcile_pending(state, systemctl)


def main():
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument("--reconcile-only", action="store_true")
    parser.add_argument("manifest", type=Path)
    parser.add_argument("systemctl", nargs="?")
    args = parser.parse_args()
    manifest = load(args.manifest)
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
        state = directory / "current.json"
        if args.reconcile_only:
            reconcile_pending(state, args.systemctl)
        else:
            apply(manifest, state, args.systemctl)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Native profile: {error}")
