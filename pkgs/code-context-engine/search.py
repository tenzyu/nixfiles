"""Refresh a private index of tracked working files before each search."""

import fcntl
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys


def git(*args):
    return subprocess.check_output(["@git@", *args])


def search(query):
    root = Path(os.fsdecode(git("rev-parse", "--show-toplevel").rstrip(b"\n"))).resolve()
    os.chdir(root)
    cache = Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache")
    key = hashlib.sha256(os.fsencode(root)).hexdigest()
    home = cache.resolve() / "cce-search" / key
    home.mkdir(parents=True, exist_ok=True)
    os.environ.update(HOME=str(home), XDG_CACHE_HOME=str(home), CCE_EMBED_PARALLEL="0")
    with (home / "lock").open("w") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        # A stable path gives CCE incremental indexing without copying Git history.
        project = home / "source"
        if project.exists():
            shutil.rmtree(project)
        project.mkdir()
        try:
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
            subprocess.run(["@cce@", "index"], cwd=project, stdout=subprocess.DEVNULL, check=True)
            subprocess.run(["@cce@", "search", "--", query], cwd=project, check=True)
        finally:
            shutil.rmtree(project)


if __name__ == "__main__":
    if len(sys.argv) != 2 or not sys.argv[1].strip():
        sys.exit("usage: cce-search 'question'")
    os.umask(0o077)
    try:
        search(sys.argv[1])
    except subprocess.CalledProcessError as error:
        sys.exit(error.returncode)
