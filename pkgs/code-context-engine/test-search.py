from contextlib import contextmanager
import os
from pathlib import Path
import signal
import subprocess
import sys
import time

app = sys.argv[1]
cache = Path.cwd() / "cache"
os.environ["XDG_CACHE_HOME"] = str(cache)
source = Path("renamed.nix")


@contextmanager
def paused_search(query):
    process = subprocess.Popen([app, query], start_new_session=True, stdout=subprocess.PIPE)
    try:
        children = Path(f"/proc/{process.pid}/task/{process.pid}/children")
        deadline = time.monotonic() + 45
        while time.monotonic() < deadline and process.poll() is None:
            for pid in children.read_text().split():
                try:
                    args = Path(f"/proc/{pid}/cmdline").read_bytes().split(b"\0")
                    if b"search" not in args:
                        continue
                    os.kill(int(pid), signal.SIGSTOP)
                except (FileNotFoundError, ProcessLookupError):
                    continue
                yield process
                return
            time.sleep(0.01)
        raise AssertionError("search did not reach the query phase")
    finally:
        if process.poll() is None:
            os.killpg(process.pid, signal.SIGKILL)
            process.wait()


with paused_search("newFeature") as first:
    source.write_text("{ interruptedFeature = true; }\n")
    with paused_search("interruptedFeature"):
        pass
    source.write_text("{ latestFeature = true; }\n")
    latest = subprocess.check_output([app, "latestFeature"], timeout=45)
    assert b"latestFeature = true" in latest and b"sample.nix" not in latest, latest
    for copy in cache.rglob(source.name):
        assert "interruptedFeature" not in copy.read_text(), f"abandoned source: {copy}"
    os.killpg(first.pid, signal.SIGCONT)
    original, _ = first.communicate(timeout=45)
    assert first.returncode == 0 and b"newFeature = true" in original, original
    assert b"renamed.nix" in original and b"sample.nix" not in original, original
