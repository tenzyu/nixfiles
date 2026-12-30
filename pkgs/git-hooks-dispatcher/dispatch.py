#!@python@ -I
import fcntl
import hashlib
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import time


def git(*args):
    return os.fsdecode(subprocess.check_output(["@git@", *args], stdin=subprocess.DEVNULL, stderr=subprocess.DEVNULL)).rstrip("\n")


def validate(path):
    text = Path(path).read_text(errors="replace")
    subject, *body = text.splitlines() or [""]
    if re.fullmatch(r'(?:Merge .+|Revert ".+"|(?:fixup|squash)! .+)', subject):
        return
    if not re.fullmatch(r'[\w-]+(?:\([^()\s][^()]*\))?!?: \S.*', subject):
        error = f"line 1: expected type(scope)!: description, got {subject!r}"
    elif body and body[0].strip() and not body[0].startswith("#"):
        error = "line 2: leave a blank line before the body"
    else:
        return
    sys.exit(f"{error}\nExample: feat(cli): add bounded search\n\nExplain the change here.")


def schedule():
    root = Path(git("rev-parse", "--show-toplevel")).resolve()
    key = hashlib.sha256(os.fsencode(root)).hexdigest()
    home = Path.home().resolve()
    cache = Path(os.getenv("XDG_CACHE_HOME") or home / ".cache").resolve()
    if not (root.is_relative_to(home / ".nixfiles") or home / "dev" in root.parents
            or any((cache / tool / key).is_dir() for tool in ("graphify", "cce-search"))):
        return
    state = cache / "agent-hooks" / "refresh" / key
    state.mkdir(parents=True, exist_ok=True, mode=0o700)
    (state / "pending").touch()
    env = os.environ.copy()
    for name in git("rev-parse", "--local-env-vars").splitlines():
        env.pop(name, None)
    subprocess.Popen([sys.executable, "-I", Path(__file__).resolve(), state], cwd=root,
                     env=env, start_new_session=True, stdin=subprocess.DEVNULL,
                     stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)


def refresh(state):
    with (state / "lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        pending = state / "pending"
        if not pending.exists():
            return
        time.sleep(0.5)
        pending.unlink()
        for command in (["cce-search", "--index-only"], ["graphify-index"]):
            if shutil.which(command[0]):
                subprocess.run(command, check=False)


hook = Path(sys.argv[0]).name
if hook == "dispatch":
    refresh(Path(sys.argv[1]))
    sys.exit()
if hook == "commit-msg":
    validate(sys.argv[1])
if hook in ("post-commit", "post-merge", "post-checkout"):
    try:
        schedule()
    except (OSError, subprocess.CalledProcessError):
        pass
try:
    common = Path(git("rev-parse", "--git-common-dir"))
except subprocess.CalledProcessError:
    # Worktree creation can fire reference-transaction before HEAD exists.
    directory = Path(os.getenv("GIT_DIR", ".git"))
    pointer = directory / "commondir"
    common = directory / pointer.read_text().strip() if pointer.exists() else directory
local = common / "hooks" / hook
if local.is_file() and os.access(local, os.X_OK) and not local.samefile(__file__):
    os.execv(local, [str(local), *sys.argv[1:]])
