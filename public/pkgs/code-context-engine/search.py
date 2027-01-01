"""Search a private index of tracked working files, refreshing it on changes."""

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


sys.path.insert(0, "@checkout@")
from checkout import IndexMiss, checkout_root, index_lock, scratch_dir, selected_sources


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


def fingerprint(root, destination=None):
    digest = hashlib.sha256(b"@cce@\0@checkout@\0")
    for relative in selected_sources("@git@", root):
        data = (root / relative).read_bytes()
        digest.update(os.fsencode(relative) + b"\0")
        digest.update(hashlib.sha256(data).digest())
        if destination is not None:
            target = destination / relative
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data)
    return digest.hexdigest()


def published(home):
    stamp = home / "fingerprint"
    if not stamp.is_file() or not (home / "source").is_dir():
        return None
    database = storage(home)
    if (database / "manifest.json").is_file() and (database / "vectors").is_dir():
        return stamp.read_text()
    return None


def refresh(root, home, previous, lock):
    writer = home / "source"
    stamp = home / "fingerprint"
    # An interrupted incremental update can leave rows outside the manifest.
    stamp.unlink(missing_ok=True)
    if not previous:
        database = storage(home)
        if database.exists():
            shutil.rmtree(database)
    if writer.exists():
        shutil.rmtree(writer)
    writer.mkdir()
    current = fingerprint(root, writer)
    run_cce(home, "index", stdout=subprocess.DEVNULL, pass_fds=(lock.fileno(),))
    if fingerprint(root) != current:
        sys.exit("Checkout changed during indexing. Retry cce-search.")
    pending = stamp.with_suffix(".tmp")
    pending.write_text(current)
    pending.replace(stamp)


def search(query, top_k, cached_only):
    root = checkout_root("@git@")
    os.chdir(root)

    def fresh(home):
        previous = published(home)
        return query is not None and previous is not None and previous == fingerprint(root)

    with ExitStack() as stack:
        with index_lock(root, "cce-search", cached_only=cached_only, fresh=fresh) as (home, lock, valid):
            if not valid:
                refresh(root, home, published(home), lock)
            if query is None:
                return
            # Matches come from the database. CCE uses the cwd for project identity
            # and writes statistics and SQLite files, so each reader gets a private copy.
            workspace = home if lock.writable() else scratch_dir(root, "cce-search")
            reader, lease = stack.enter_context(reader_workspace(workspace))
            (reader / "source").mkdir()
            snapshot = storage(reader)
            snapshot.parent.mkdir(parents=True)
            subprocess.run(
                ["@cp@", "-R", "--no-preserve=mode", "--reflink=auto", storage(home), snapshot],
                check=True, pass_fds=(lock.fileno(), lease),
            )
        if not cached_only:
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
    parser.add_argument("--cached-only", action="store_true", help="Skip cold, busy or stale indexes")
    group = parser.add_mutually_exclusive_group(required=True)
    group.add_argument("--index-only", action="store_true")
    group.add_argument("query", nargs="?")
    args = parser.parse_args()
    if args.cached_only and args.index_only:
        parser.error("--cached-only requires a query")
    if (args.query is not None and not args.query.strip()) or args.top_k < 1:
        parser.error("provide a nonempty query and a positive result limit")
    os.umask(0o077)
    try:
        search(args.query, args.top_k, args.cached_only)
    except IndexMiss as miss:
        print(miss)
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
