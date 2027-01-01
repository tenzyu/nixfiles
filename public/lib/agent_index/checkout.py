from contextlib import contextmanager
import errno
import fcntl
import hashlib
import os
from pathlib import Path
import re
import shutil
import stat
import subprocess


def checkout_root(git):
    path = subprocess.check_output([git, "rev-parse", "--show-toplevel"])
    return Path(os.fsdecode(path.rstrip(b"\n"))).resolve()


def cache_root():
    return Path(os.getenv("XDG_CACHE_HOME") or Path.home() / ".cache").resolve()


def cache_key(root):
    return hashlib.sha256(os.fsencode(root)).hexdigest()


def private_dir(path, *, create=True):
    if create:
        path.mkdir(mode=0o700, exist_ok=True)
    info = path.lstat()
    if not stat.S_ISDIR(info.st_mode) or info.st_uid != os.getuid() or info.st_mode & 0o077:
        raise PermissionError(f"Unsafe index directory: {path}")
    return path


def scratch_dir(root, tool, *, create=True):
    # A stable, private namespace lets sandboxed searches share completed generations.
    tmp = Path(os.getenv("TMPDIR") or "/tmp").resolve()
    if tmp.is_relative_to(root) or not os.access(tmp, os.W_OK):
        tmp = Path("/tmp")
    if tmp.is_relative_to(root):
        raise PermissionError(f"Index inside checkout: {tmp}")
    parent = tmp.stat()
    if (parent.st_uid not in (0, os.getuid()) or
            (parent.st_mode & 0o022 and not parent.st_mode & stat.S_ISVTX)):
        raise PermissionError(f"Unsafe temporary directory: {tmp}")
    private = private_dir(tmp / f"agent-index-{os.getuid()}", create=create)
    return private_dir(private / f"{tool}-{cache_key(root)}", create=create)


def cache_home(root, tool, *, create):
    cache = cache_root()
    if cache.is_relative_to(root):
        raise PermissionError(f"Index inside checkout: {cache}")
    if create:
        cache.mkdir(mode=0o700, parents=True, exist_ok=True)
    info = cache.stat()
    if info.st_uid != os.getuid() or info.st_mode & 0o022:
        raise PermissionError(f"Unsafe cache root: {cache}")
    directory = private_dir(cache / tool, create=create)
    return private_dir(directory / cache_key(root), create=create)


class IndexMiss(Exception):
    pass


def open_lock(home, cached_only):
    path = home / "lock"
    if not cached_only and os.access(home, os.W_OK):
        try:
            return path.open("a")
        except OSError as error:
            if error.errno not in (errno.EROFS, errno.EACCES, errno.EPERM):
                raise
    return path.open("r")


@contextmanager
def index_lock(root, tool, *, cached_only, fresh):
    # Prefer a fresh read-only generation before falling back to temporary storage.
    reason = "cold"
    for location in (cache_home, scratch_dir):
        try:
            home = location(root, tool, create=not cached_only)
            lock = open_lock(home, cached_only)
        except (FileNotFoundError, PermissionError):
            continue
        except OSError as error:
            if error.errno != errno.EROFS:
                raise
            continue

        with lock:
            flags = fcntl.LOCK_EX if lock.writable() else fcntl.LOCK_SH
            try:
                fcntl.flock(lock, flags | (fcntl.LOCK_NB if cached_only else 0))
            except BlockingIOError:
                raise IndexMiss("busy") from None
            valid = fresh(home)
            if lock.writable() or valid:
                yield home, lock, valid
                return
            if (home / "fingerprint").exists():
                reason = "stale"
    if cached_only:
        raise IndexMiss(reason)
    raise SystemExit(f"No private writable directory for {tool}")


def selected_sources(git, root):
    extensions = "just nix py sh md js mjs jsx ts tsx go rs toml yaml yml cs csproj cpp c h hpp sql svelte vue json java css html"
    paths = subprocess.check_output([git, "ls-files", "-z", "--cached", "--", "justfile", "*/justfile",
                                     *(f"*.{ext}" for ext in extensions.split())])
    for name in paths.split(b"\0"):
        if not name:
            continue
        relative = Path(os.fsdecode(name))
        if any(re.search(r"^\.env|(^|[._-])(secrets?|credentials?|lock|lockfile)([._-]|$)",
                         part, re.I) for part in relative.parts):
            continue
        src = root / relative
        if not src.is_file() or src.resolve() != src or src.stat().st_size > 1024 * 1024:
            continue
        yield relative


def copy_sources(git, root, project):
    for relative in selected_sources(git, root):
        dst = project / relative
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(root / relative, dst)
