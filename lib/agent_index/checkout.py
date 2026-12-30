"""A tracked, private working copy for local code indexes."""
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess


def checkout(git, tool):
    root = Path(os.fsdecode(subprocess.check_output([git, "rev-parse", "--show-toplevel"]).rstrip(b"\n"))).resolve()
    os.chdir(root)
    key = hashlib.sha256(os.fsencode(root)).hexdigest()
    cache = Path(os.getenv("XDG_CACHE_HOME") or Path.home() / ".cache").resolve()
    home = cache / tool / key
    home.mkdir(parents=True, exist_ok=True)
    return root, home


def copy_sources(git, root, project):
    extensions = "nix py sh md js mjs jsx ts tsx go rs toml yaml yml cs csproj cpp c h hpp sql svelte vue json java css html"
    paths = subprocess.check_output([git, "ls-files", "-z", "--cached", "--", "justfile",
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
