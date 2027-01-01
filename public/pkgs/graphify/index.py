#!@python@ -I
import fcntl
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys

sys.path.insert(0, "@checkout@")
from checkout import checkout, copy_sources


def fingerprint():
    # Stat tracked paths only. copy_sources owns content selection on refresh.
    paths = subprocess.check_output(["@git@", "ls-files", "-z", "--cached"])
    digest = hashlib.sha256(b"@graphify@" + paths)
    for path in paths.split(b"\0")[:-1]:
        try:
            info = os.lstat(path)
        except (FileNotFoundError, NotADirectoryError):
            digest.update(b"missing\0")
        else:
            digest.update(f"{info.st_ino}:{info.st_ctime_ns}\0".encode())
    return digest.hexdigest()


os.umask(0o077)
root, home = checkout("@git@", "graphify")
env = dict(os.environ, GRAPHIFY_OUT=str(home), HOME=str(home))
source = home / "source"
search = Path(sys.argv[0]).name == "graphify-search"
with (home / "lock").open("a") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    stamp = home / "fingerprint"
    current = fingerprint()
    if (not search or not (home / "graph.json").exists() or not source.is_dir()
            or not stamp.exists() or stamp.read_text() != current):
        stamp.unlink(missing_ok=True)
        if source.exists():
            shutil.rmtree(source)
        source.mkdir()
        copy_sources("@git@", root, source)
        update = subprocess.run(
            ["@graphify@", "update", "."], cwd=source, env=env,
            stdout=subprocess.PIPE if search else sys.stderr, stderr=subprocess.STDOUT,
            pass_fds=(lock.fileno(),),
        )
        if update.returncode:
            if search:
                sys.stderr.buffer.write(update.stdout)
            sys.exit(update.returncode if update.returncode > 0 else 128 - update.returncode)
        stamp.write_text(current)
    if search:
        result = subprocess.run(["@graphify@", "query", *sys.argv[1:]], cwd=source,
                                env=dict(env, GRAPHIFY_SEARCH="1"), pass_fds=(lock.fileno(),))
        status = result.returncode
        sys.exit(status if status >= 0 else 128 - status)
