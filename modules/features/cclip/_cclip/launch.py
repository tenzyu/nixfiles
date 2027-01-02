"""Open configured clipboard storage without changing existing permissions."""

import fcntl
import os
from pathlib import Path
import stat
import sys


def storage():
    base = os.environ.get("XDG_DATA_HOME") or os.environ["HOME"] + "/.local/share"
    path = Path(base) / "nixfiles-cclip"
    if not path.is_absolute() or ".." in path.parts:
        sys.exit("Cclip requires an absolute data directory")

    # Walk from the root with no symlink traversal, including during creation.
    # A sticky shared ancestor (e.g. /tmp) protects the next owned component.
    flags = os.O_DIRECTORY | os.O_NOFOLLOW
    parent = os.open("/", os.O_PATH | flags)
    for i, name in enumerate(path.parts[1:], 1):
        try:
            os.mkdir(name, 0o700, dir_fd=parent)
        except FileExistsError:
            pass
        private = i == len(path.parts) - 1
        fd = os.open(name, flags | (os.O_RDONLY if private else os.O_PATH), dir_fd=parent)
        os.close(parent)
        info = os.fstat(fd)
        if private:
            if info.st_uid != os.getuid() or info.st_mode & 0o077:
                sys.exit("Unsafe Cclip data directory")
        elif info.st_uid not in (0, os.getuid()) or (
            info.st_mode & 0o022 and not info.st_mode & stat.S_ISVTX
        ):
            sys.exit("Unsafe Cclip data parent")
        parent = fd
    return parent


def main():
    program, *args = sys.argv[1:]
    os.umask(0o077)
    directory = storage()
    if Path(program).name == "cclipd":
        # The daemon keeps the directory lock across exec. No lock file to truncate.
        try:
            fcntl.flock(directory, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError:
            return

    for suffix in ("", "-journal", "-wal", "-shm"):
        try:
            info = os.stat("db.sqlite3" + suffix, dir_fd=directory, follow_symlinks=False)
        except FileNotFoundError:
            continue
        if not stat.S_ISREG(info.st_mode) or info.st_uid != os.getuid() or info.st_nlink != 1:
            sys.exit("Unsafe Cclip database or journal")

    os.set_inheritable(directory, True)
    os.environ["NIXFILES_CCLIP_DB"] = f"/proc/self/fd/{directory}/db.sqlite3"
    os.execv(program, [program, *args])


if __name__ == "__main__":
    main()
