"""Refresh a private index of tracked working files before each search."""

import argparse
from contextlib import ExitStack, contextmanager
import fcntl
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import mkdtemp
from types import SimpleNamespace

sys.path.insert(0, "@site@")
from context_engine.utils import project_storage_dir


def git(*args):
    return subprocess.check_output(["@git@", *args])


@contextmanager
def directory_lock(path, flags=fcntl.LOCK_EX):
    fd = os.open(path, os.O_DIRECTORY)
    try:
        fcntl.flock(fd, flags)
        yield fd
    finally:
        os.close(fd)


@contextmanager
def reader_workspace(home):
    with ExitStack() as stack:
        with directory_lock(home):
            for path in home.glob("reader-*"):
                try:
                    with directory_lock(path, fcntl.LOCK_EX | fcntl.LOCK_NB):
                        shutil.rmtree(path)
                except (BlockingIOError, FileNotFoundError):
                    continue

            reader = Path(mkdtemp(dir=home, prefix="reader-"))
            lease = stack.enter_context(directory_lock(reader))
            stack.callback(shutil.rmtree, reader)
        yield reader, lease


def search(query, top_k):
    root = Path(os.fsdecode(git("rev-parse", "--show-toplevel").rstrip(b"\n"))).resolve()
    os.chdir(root)
    cache = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
    key = hashlib.sha256(os.fsencode(root)).hexdigest()
    home = cache.resolve() / "cce-search" / key
    home.mkdir(parents=True, exist_ok=True)
    with reader_workspace(home) as (reader, lease):
        source = reader / "source"
        source.mkdir()
        copy_sources(root, source)
        writer = home / "source"
        with (home / "lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            if writer.exists():
                shutil.rmtree(writer)
            source.rename(writer)
            try:
                fds = (lock.fileno(), lease)
                run_cce(home, "index", stdout=subprocess.DEVNULL, pass_fds=fds)
                # CCE search writes statistics and opens SQLite databases for writing.
                snapshot = storage(reader)
                snapshot.parent.mkdir(parents=True)
                subprocess.run(
                    ["@cp@", "-a", "--reflink=auto", storage(home), snapshot],
                    check=True, pass_fds=fds,
                )
            finally:
                writer.rename(source)
        run_cce(reader, "search", "--top-k", str(top_k), "--", query, pass_fds=(lease,))


def storage(home):
    config = SimpleNamespace(storage_path=home / ".cce" / "projects")
    return project_storage_dir(config, home / "source")


def run_cce(home, *args, **kwargs):
    env = dict(os.environ, HOME=str(home), XDG_CACHE_HOME=str(home), CCE_EMBED_PARALLEL="0")
    subprocess.run(["@cce@", *args], cwd=home / "source", env=env, check=True, **kwargs)


def copy_sources(root, project):
    paths = git(
        "ls-files", "-z", "--cached", "--", "*.nix", "*.py", "*.sh",
        "*.md", "*.js", "*.mjs", "*.ts", "*.tsx", "*.go", "*.rs", "justfile",
    )
    for name in paths.split(b"\0"):
        if not name:
            continue
        relative = Path(os.fsdecode(name))
        if any(part.lower() in {"secrets", ".secrets"} or part.startswith(".env") for part in relative.parts):
            continue
        src = root / relative
        if not src.is_file() or src.resolve() != src or src.stat().st_size > 1024 * 1024:
            continue
        dst = project / src.relative_to(root)
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--top-k", type=int, default=3, help="Maximum results (default 3)")
    parser.add_argument("query")
    args = parser.parse_args()
    if not args.query.strip() or args.top_k < 1:
        parser.error("provide a nonempty query and a positive result limit")
    os.umask(0o077)
    try:
        search(args.query, args.top_k)
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
