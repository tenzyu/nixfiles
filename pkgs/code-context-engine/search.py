"""Refresh a private index of tracked working files before each search."""

import fcntl
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys
from tempfile import TemporaryDirectory
from types import SimpleNamespace

sys.path.insert(0, "@site@")
from context_engine.utils import project_storage_dir


def git(*args):
    return subprocess.check_output(["@git@", *args])


def search(query):
    root = Path(os.fsdecode(git("rev-parse", "--show-toplevel").rstrip(b"\n"))).resolve()
    os.chdir(root)
    cache = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
    key = hashlib.sha256(os.fsencode(root)).hexdigest()
    home = cache.resolve() / "cce-search" / key
    home.mkdir(parents=True, exist_ok=True)
    with TemporaryDirectory(dir=home) as temp:
        reader = Path(temp)
        source = reader / "source"
        source.mkdir()
        copy_sources(root, source)
        writer = home / "source"
        with (home / "lock").open("w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            if writer.exists():
                shutil.rmtree(writer)
            source.rename(writer)
            try:
                run_cce(home, "index", stdout=subprocess.DEVNULL)
                # CCE search writes statistics and opens SQLite databases for writing.
                snapshot = storage(reader)
                snapshot.parent.mkdir(parents=True)
                subprocess.run(["@cp@", "-a", "--reflink=auto", storage(home), snapshot], check=True)
            finally:
                writer.rename(source)
        run_cce(reader, "search", "--", query)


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
    if len(sys.argv) != 2 or not sys.argv[1].strip():
        sys.exit("usage: cce-search 'question'")
    os.umask(0o077)
    try:
        search(sys.argv[1])
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
