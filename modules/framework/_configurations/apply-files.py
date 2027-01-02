import argparse
from dataclasses import dataclass, field
import fcntl
from itertools import chain
import json
import os
from pathlib import Path
import stat
import subprocess
import sys
import tempfile
from typing import Any, Literal

ReconcileAction = Literal["stop", "start", "try-restart"]


def absolute(value: str | Path) -> Path:
    path = Path(value)
    if any((not path.is_absolute(), path == Path("/"), ".." in path.parts)):
        raise ValueError(f"invalid absolute profile path: {value}")
    return path


def mode(path: Path) -> int:
    try:
        return path.lstat().st_mode
    except FileNotFoundError:
        return 0


def link_at(path: Path) -> str | None:
    return os.readlink(path) if stat.S_ISLNK(mode(path)) else None


def check_directory(path: Path) -> None:
    for parent in reversed((path, *path.parents)):
        if stat.S_IFMT(mode(parent)) not in (0, stat.S_IFDIR):
            raise ValueError(f"expected a directory, found an existing entry: {parent}")


def load(path: Path) -> dict[str, Any]:
    return json.loads(path.read_text())


def load_or(path: Path, factory) -> dict[str, Any]:
    return load(path) if path.exists() else factory()


def record(path: Path, value: dict[str, Any]) -> None:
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


@dataclass(frozen=True, slots=True)
class FileEntry:
    path: Path
    source: Path
    recursive: bool


@dataclass(frozen=True, slots=True)
class UnitRecord:
    source: str
    targets: tuple[str, ...]
    link: str | None = None

    def to_dict(self) -> dict[str, Any]:
        return {"source": self.source, "targets": list(self.targets), "link": self.link}

    @classmethod
    def parse(cls, raw: dict[str, Any]) -> "UnitRecord":
        return cls(str(raw["source"]), tuple(raw["targets"]), raw.get("link"))


@dataclass(frozen=True, slots=True)
class ManagerState:
    units: dict[str, UnitRecord] = field(default_factory=dict)
    environment: dict[str, str] = field(default_factory=dict)

    def to_dict(self) -> dict[str, Any]:
        return {"units": {k: u.to_dict() for k, u in self.units.items()}, "managerEnvironment": dict(self.environment)}

    @classmethod
    def parse(cls, raw: dict[str, Any]) -> "ManagerState":
        return cls({k: UnitRecord.parse(v) for k, v in raw.get("units", {}).items()}, dict(raw.get("managerEnvironment", {})))


@dataclass(frozen=True, slots=True)
class AppliedState:
    links: dict[str, str] = field(default_factory=dict)
    manager: ManagerState = field(default_factory=ManagerState)

    def to_dict(self) -> dict[str, Any]:
        return {"links": dict(self.links), "manager": self.manager.to_dict()}

    @classmethod
    def parse(cls, raw: dict[str, Any]) -> "AppliedState":
        return cls(dict(raw.get("links", {})), ManagerState.parse(raw.get("manager", {})))


@dataclass(frozen=True, slots=True)
class ProfileManifest:
    home: Path
    state_directory: Path
    directories: tuple[Path, ...] = ()
    files: tuple[FileEntry, ...] = ()
    units: dict[str, UnitRecord] = field(default_factory=dict)
    environment: dict[str, str] = field(default_factory=dict)

    @classmethod
    def parse(cls, raw: dict[str, Any]) -> "ProfileManifest":
        return cls(
            absolute(raw["home"]),
            absolute(raw["stateDirectory"]),
            tuple(absolute(p) for p in raw.get("directories", ())),
            tuple(FileEntry(absolute(e["path"]), absolute(e["source"]), bool(e["recursive"])) for e in raw.get("files", ())),
            {k: UnitRecord.parse(v) for k, v in raw.get("units", {}).items()},
            dict(raw.get("managerEnvironment", {})),
        )


def source_files(source: Path):
    for entry in sorted(source.iterdir()):
        if stat.S_ISDIR(mode(entry)):
            yield from source_files(entry)
        else:
            yield entry


def collect(entries: tuple[FileEntry, ...]) -> dict[Path, str]:
    links: dict[Path, str] = {}
    for entry in entries:
        if entry.recursive:
            if not entry.source.is_dir():
                raise ValueError(f"recursive profile source is not a directory: {entry.source}")
            pairs = ((entry.path / item.relative_to(entry.source), item) for item in source_files(entry.source))
        else:
            pairs = ((entry.path, entry.source),)
        for path, item in pairs:
            if path in links:
                raise ValueError(f"duplicate profile destination: {path}")
            links[path] = str(item)
    return links


def build_manager_state(units: dict[str, UnitRecord], environment: dict[str, str], links: dict[Path, str]) -> ManagerState:
    unit_links = {(path.name, source): str(path) for path, source in links.items()}
    return ManagerState(
        {name: UnitRecord(u.source, u.targets, unit_links.get((name, u.source))) for name, u in units.items()},
        dict(environment),
    )


def manager_runtime() -> Path:
    return Path(f"/run/user/{os.getuid()}")


def owns_fragment(fragment: str, units: list[UnitRecord], *, removed: bool = False) -> bool:
    if not fragment:
        return False
    path = absolute(fragment)
    resolved = path.resolve()
    retired = (str(path), str(resolved)) * removed
    return any(str(resolved) == u.source or (u.link in retired and not mode(Path(u.link))) for u in units)


def reconcile(systemctl: str | None, previous: ManagerState, desired: ManagerState, pending: dict[str, Any], save) -> bool:
    runtime = manager_runtime()
    if not systemctl or not stat.S_ISSOCK(mode(runtime / "systemd/private")):
        return False
    env = dict(os.environ, XDG_RUNTIME_DIR=str(runtime), DBUS_SESSION_BUS_ADDRESS=f"unix:path={runtime}/bus")
    old_units, units = previous.units, desired.units
    old_env, new_env = previous.environment, desired.environment
    attempted = pending["attempted"]
    attempted_units: dict[str, list[dict[str, Any]]] = attempted["units"]

    def run(*args: str, **kwargs: Any) -> subprocess.CompletedProcess[str]:
        return subprocess.run([systemctl, "--user", *args], env=env, text=True, **kwargs)

    def active(name: str) -> bool:
        result = run("is-active", "--quiet", "--", name)
        # systemctl reserves 3 for inactive and 4 for an unknown unit.
        if result.returncode not in (0, 3, 4):
            result.check_returncode()
        return result.returncode == 0

    def fragment(name: str) -> str:
        return run("show", "--property=FragmentPath", "--value", "--", name, check=True,
                   stdout=subprocess.PIPE).stdout.strip()

    def remember(name: str, unit: UnitRecord, was_active: bool) -> None:
        raw_unit = unit.to_dict()
        claims = attempted_units.setdefault(name, [])
        if raw_unit not in claims:
            claims.append(raw_unit)
        attempted["active"] = sorted({*attempted["active"], *([name] * was_active)})
        save()

    def unit_action(name: str, unit: UnitRecord, old: UnitRecord | None, running: bool) -> ReconcileAction | None:
        was_active = name in attempted["active"]
        if running:
            claims = [UnitRecord.parse(c) for c in attempted_units.get(name, ())] + list(filter(None, (old,)))
            return "try-restart" if any(chain((was_active,), (c != unit for c in claims))) else None
        new_targets = set(unit.targets) - set(getattr(old, "targets", ()))
        return "start" if any(chain((was_active,), (active(t) for t in sorted(new_targets)))) else None

    # Stop only still-loaded profile fragments before reloading unit lookup,
    # which can reveal a native unit with the same name.
    for name in sorted((old_units.keys() | attempted_units.keys()) - units.keys()):
        claims = [UnitRecord.parse(c) for c in attempted_units.get(name, ())] + list(filter(None, (old_units.get(name),)))
        if owns_fragment(fragment(name), claims, removed=True):
            remember(name, claims[0], active(name))
            run("stop", "--", name, check=True)

    changed_env = set(attempted["environment"]) | {k for k, _ in old_env.items() ^ new_env.items()}
    if changed_env:
        attempted["environment"] = sorted(changed_env)
        save()
    run("daemon-reload", check=True)
    if removed := sorted(changed_env - new_env.keys()):
        run("unset-environment", *removed, check=True)
    if updates := [f"{k}={new_env[k]}" for k in sorted(changed_env & new_env.keys())]:
        run("set-environment", *updates, check=True)

    for name in sorted({k for k, _ in units.items() - old_units.items()} | (units.keys() & attempted_units.keys())):
        unit, old = units[name], old_units.get(name)
        running = active(name)
        action = unit_action(name, unit, old, running)
        if action is None:
            continue
        if not owns_fragment(fragment(name), [unit]):
            raise ValueError(f"user manager did not load the profile fragment: {name}")
        remember(name, unit, running)
        run(action, "--", name, check=True)
    return True


def load_current(state: Path) -> AppliedState:
    return AppliedState.parse(load_or(state, dict))


def load_pending(path: Path) -> dict[str, Any]:
    return load_or(path, lambda: {"attempted": {"units": {}, "environment": [], "active": []}})


def reconcile_pending(state: Path, systemctl: str | None) -> None:
    path = state.with_name("pending.json")
    pending = load_pending(path)
    if "manager" not in pending:
        return
    current = load_current(state)
    desired = ManagerState.parse(pending["manager"])
    if current.manager != desired or any(pending["attempted"].values()):
        if not reconcile(systemctl, current.manager, desired, pending, lambda: record(path, pending)):
            return
        record(state, AppliedState(current.links, desired).to_dict())
    path.unlink()


def apply(raw_manifest: dict[str, Any] | ProfileManifest, state: Path, systemctl: str | None) -> None:
    manifest = raw_manifest if isinstance(raw_manifest, ProfileManifest) else ProfileManifest.parse(raw_manifest)
    links = collect(manifest.files)
    directories = set(manifest.directories)
    previous = load_current(state)
    pending_path = state.with_name("pending.json")
    pending = load_pending(pending_path)
    pend_links, prev_links = pending.get("links", {}), {p: (s,) for p, s in previous.links.items()}
    owned = {absolute(p): {*pend_links.get(p, ()), *prev_links.get(p, ())} for p in pend_links.keys() | prev_links.keys()}

    required_dirs = directories | {p.parent for p in links}
    for path in required_dirs:
        if any(parent in links for parent in (path, *path.parents)):
            raise ValueError(f"profile link overlaps a required directory: {path}")
        check_directory(path)

    for path, source in links.items():
        current = link_at(path)
        owned_sources = owned.setdefault(path, set())
        owned_sources.add(source)
        if mode(path) and current not in owned_sources:
            raise ValueError(f"refusing to replace an existing entry: {path}")

    # Journal both generations before changing links so interrupted runs are retryable.
    pending.pop("manager", None)
    pending["links"] = {str(p): sorted(s) for p, s in owned.items()}
    record(pending_path, pending)

    for path in sorted(required_dirs):
        path.mkdir(parents=True, exist_ok=True)
    for path, source in links.items():
        current = link_at(path)
        if current == source:
            continue
        if not mode(path):
            path.symlink_to(source)
            continue
        if current not in owned[path]:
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

    record(state, AppliedState({str(p): s for p, s in links.items()}, previous.manager).to_dict())
    del pending["links"]
    pending["manager"] = build_manager_state(manifest.units, manifest.environment, links).to_dict()
    record(pending_path, pending)
    reconcile_pending(state, systemctl)


def main() -> None:
    os.umask(0o077)
    parser = argparse.ArgumentParser()
    parser.add_argument("--reconcile-only", action="store_true")
    parser.add_argument("manifest", type=Path)
    parser.add_argument("systemctl", nargs="?")
    args = parser.parse_args()
    manifest = ProfileManifest.parse(load(args.manifest))
    if manifest.home != Path(os.environ["HOME"]):
        raise ValueError(f"profile home disagrees with the account home: {manifest.home}")
    check_directory(manifest.home)
    if not manifest.home.is_dir():
        raise ValueError(f"account home is unavailable: {manifest.home}")
    check_directory(manifest.state_directory)
    manifest.state_directory.mkdir(parents=True, exist_ok=True)
    fd = os.open(manifest.state_directory / "lock", os.O_CREAT | os.O_NOFOLLOW | os.O_RDWR, 0o600)
    with os.fdopen(fd, "w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        state = manifest.state_directory / "current.json"
        if args.reconcile_only:
            reconcile_pending(state, args.systemctl)
        else:
            apply(manifest, state, args.systemctl)


if __name__ == "__main__":
    try:
        main()
    except (OSError, ValueError, subprocess.CalledProcessError) as error:
        sys.exit(f"Native profile: {error}")
