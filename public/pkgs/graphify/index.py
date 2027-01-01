#!@python@ -I
import hashlib
import os
from pathlib import Path
import shutil
import subprocess
import sys

sys.path.insert(0, "@checkout@")
from checkout import IndexMiss, checkout_root, copy_sources, index_lock, selected_sources


def fingerprint(root):
    digest = hashlib.sha256(b"@graphify@\0@checkout@\0")
    for path in selected_sources("@git@", root):
        info = (root / path).stat()
        digest.update(os.fsencode(path) + b"\0")
        digest.update(f"{info.st_ino}:{info.st_ctime_ns}\0".encode())
    return digest.hexdigest()


def update(root, home, env, search, lock):
    source = home / "source"
    stamp = home / "fingerprint"
    stamp.unlink(missing_ok=True)
    current = fingerprint(root)
    if source.exists():
        shutil.rmtree(source)
    source.mkdir()
    copy_sources("@git@", root, source)
    result = subprocess.run(
        ["@graphify@", "update", "."], cwd=source, env=env,
        stdout=subprocess.PIPE if search else sys.stderr, stderr=subprocess.STDOUT,
        pass_fds=(lock.fileno(),),
    )
    if result.returncode:
        if search:
            sys.stderr.buffer.write(result.stdout)
        sys.exit(result.returncode if result.returncode > 0 else 128 - result.returncode)
    if fingerprint(root) != current or not (home / "graph.json").is_file():
        sys.exit("Graph unavailable or checkout changed during indexing. Retry graphify-index.")
    stamp.write_text(current)


def main():
    root = checkout_root("@git@")
    os.chdir(root)
    search = Path(sys.argv[0]).name == "graphify-search"
    cached_only = not search and sys.argv[1:] == ["--cached-only"]

    def fresh(home):
        stamp = home / "fingerprint"
        return ((search or cached_only) and (home / "graph.json").is_file()
                and (home / "source").is_dir() and stamp.is_file()
                and stamp.read_text() == fingerprint(root))

    with index_lock(root, "graphify", cached_only=cached_only, fresh=fresh) as (home, lock, valid):
        if cached_only:
            with (home / "graph.json").open("rb") as graph:
                shutil.copyfileobj(graph, sys.stdout.buffer)
            return
        env = dict(os.environ, GRAPHIFY_OUT=str(home), HOME=str(home), XDG_CACHE_HOME=str(home))
        if not valid:
            update(root, home, env, search, lock)
        if search:
            result = subprocess.run(["@graphify@", "query", *sys.argv[1:]], cwd=home / "source",
                                    env=dict(env, GRAPHIFY_SEARCH="1"), pass_fds=(lock.fileno(),))
            status = result.returncode
            sys.exit(status if status >= 0 else 128 - status)


if __name__ == "__main__":
    os.umask(0o077)
    try:
        main()
    except IndexMiss as miss:
        sys.exit(str(miss))
