"""Refresh a private index of tracked working files before each search."""

import argparse
from contextlib import ExitStack, contextmanager
import fcntl
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import mkdtemp
from types import SimpleNamespace

sys.path.insert(0, "@site@")
from context_engine.utils import project_storage_dir


sys.path.insert(0, "@checkout@")
from checkout import checkout, copy_sources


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
    root, home = checkout("@git@", "cce-search")
    with reader_workspace(home) as (reader, lease):
        source = reader / "source"
        source.mkdir()
        copy_sources("@git@", root, source)
        writer = home / "source"
        with (home / "lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            if writer.exists():
                shutil.rmtree(writer)
            source.rename(writer)
            try:
                fds = (lock.fileno(), lease)
                run_cce(home, "index", stdout=subprocess.DEVNULL, pass_fds=fds)
                if query is None:
                    return
                # CCE search writes statistics and opens SQLite databases for writing.
                snapshot = storage(reader)
                snapshot.parent.mkdir(parents=True)
                subprocess.run(
                    ["@cp@", "-a", "--reflink=auto", storage(home), snapshot],
                    check=True, pass_fds=fds,
                )
            finally:
                writer.rename(source)
        print("Semantic matches in selected tracked files. For exact search: rg -n -F -- TERM PATH", flush=True)
        run_cce(reader, "search", "--top-k", str(top_k), "--", query, pass_fds=(lease,))


def storage(home):
    config = SimpleNamespace(storage_path=home / ".cce" / "projects")
    return project_storage_dir(config, home / "source")


def run_cce(home, *args, **kwargs):
    env = dict(os.environ, HOME=str(home), XDG_CACHE_HOME=str(home), CCE_EMBED_PARALLEL="0")
    subprocess.run(["@cce@", *args], cwd=home / "source", env=env, check=True, **kwargs)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--top-k", type=int, default=3, help="Maximum results (default 3)")
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--index-only", action="store_true")
    group.add_argument("query", nargs="?")
    args = parser.parse_args()
    if (args.query is not None and not args.query.strip()) or args.top_k < 1:
        parser.error("provide a nonempty query and a positive result limit")
    os.umask(0o077)
    try:
        search(args.query, args.top_k)
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
