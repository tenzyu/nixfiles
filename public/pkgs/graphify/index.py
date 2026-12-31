#!@python@ -I
import fcntl
import os
from pathlib import Path
import shutil
import subprocess
import sys

sys.path.insert(0, "@checkout@")
from checkout import checkout, copy_sources

os.umask(0o077)
root, home = checkout("@git@", "graphify")
env = dict(os.environ, GRAPHIFY_OUT=str(home), HOME=str(home))
source = home / "source"
search = Path(sys.argv[0]).name == "graphify-search"
with (home / "lock").open("a") as lock:
    fcntl.flock(lock, fcntl.LOCK_EX)
    if not search or not (home / "graph.json").exists():
        if source.exists():
            shutil.rmtree(source)
        source.mkdir()
        copy_sources("@git@", root, source)
        subprocess.run(["@graphify@", "update", "."], cwd=source, env=env,
                       stdout=sys.stderr, pass_fds=(lock.fileno(),), check=True)
    if search:
        result = subprocess.run(["@graphify@", "query", *sys.argv[1:]], cwd=source,
                                env=dict(env, GRAPHIFY_SEARCH="1"), pass_fds=(lock.fileno(),))
        status = result.returncode
        sys.exit(status if status >= 0 else 128 - status)
