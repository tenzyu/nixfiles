import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess


def checkout_root(git):
    path = subprocess.check_output([git, "rev-parse", "--show-toplevel"])
    return Path(os.fsdecode(path.rstrip(b"\n"))).resolve()


def cache_root():
    return Path(os.getenv("XDG_CACHE_HOME") or Path.home() / ".cache").resolve()


def cache_key(root):
    return hashlib.sha256(os.fsencode(root)).hexdigest()


def cache_dir(root, tool, *, create=True):
    home = cache_root() / tool / cache_key(root)
    if create:
        home.mkdir(parents=True, exist_ok=True)
    return home


def checkout(git, tool):
    root = checkout_root(git)
    os.chdir(root)
    return root, cache_dir(root, tool)


def copy_sources(git, root, project):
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
        dst = project / relative
        dst.parent.mkdir(parents=True, exist_ok=True)
        shutil.copy2(src, dst)
