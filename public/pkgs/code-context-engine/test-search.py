from contextlib import contextmanager
import os
from pathlib import Path
import signal
import subprocess
import sys
import time

app = sys.argv[1]
cache = Path(os.environ["XDG_CACHE_HOME"])
source = Path("renamed.nix")


@contextmanager
def paused_search(query):
    phase = b"index" if query == "--index-only" else b"search"
    process = subprocess.Popen([app, query], start_new_session=True, stdout=subprocess.PIPE)
    try:
        children = Path(f"/proc/{process.pid}/task/{process.pid}/children")
        deadline = time.monotonic() + 45
        while time.monotonic() < deadline and process.poll() is None:
            for pid in children.read_text().split():
                try:
                    args = Path(f"/proc/{pid}/cmdline").read_bytes().split(b"\0")
                    if phase not in args:
                        continue
                    os.kill(int(pid), signal.SIGSTOP)
                except (FileNotFoundError, ProcessLookupError):
                    continue
                yield process
                return
            time.sleep(0.01)
        raise AssertionError(f"search did not reach {phase}")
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


(home,) = (cache / "cce-search").iterdir()
stamp = home / "fingerprint"
before = source.stat()
source.write_text("{ sharedFeature = true; }\n")
os.utime(source, ns=(before.st_atime_ns, before.st_mtime_ns))
assert subprocess.check_output([app, "--cached-only", "sharedFeature"]).strip() == b"stale"

readers = [subprocess.Popen([app, "sharedFeature"], stdout=subprocess.PIPE) for _ in range(6)]
for reader in readers:
    output, _ = reader.communicate(timeout=90)
    assert reader.returncode == 0 and b"sharedFeature = true" in output, output
published = stamp.stat()
subprocess.check_call([app, "sharedFeature"], stdout=subprocess.DEVNULL, timeout=45)
assert os.path.samestat(published, stamp.stat())

with paused_search("--index-only"):
    assert not stamp.exists()
    assert subprocess.check_output([app, "--cached-only", "sharedFeature"], timeout=5).strip() == b"busy"

# An interrupted writer may have created rows for files absent from its old manifest.
(manifest,) = home.glob(".cce/projects/*/manifest.json")
partial = manifest.parent / "partial"
partial.touch()
recovered = subprocess.check_output([app, "sharedFeature"], timeout=45)
assert b"sharedFeature = true" in recovered and not partial.exists(), recovered

# A read-only published database can still serve private writable readers.
home.chmod(0o500)
(home / "lock").chmod(0o400)
try:
    warm = subprocess.check_output([app, "sharedFeature"], timeout=45)
    assert b"sharedFeature = true" in warm, warm
    source.write_text("{ sandboxFeature = true; }\n")
    result = subprocess.check_output([app, "sandboxFeature"], timeout=45)
    assert b"sandboxFeature = true" in result, result
    temporary = Path(os.environ["TMPDIR"]) / f"agent-index-{os.getuid()}" / f"cce-search-{home.name}"
    generation = (temporary / "fingerprint").stat()
    result = subprocess.check_output([app, "--cached-only", "sandboxFeature"], timeout=45)
    assert b"sandboxFeature = true" in result, result
    assert os.path.samestat(generation, (temporary / "fingerprint").stat())
    assert not list(temporary.glob("reader-*"))
finally:
    home.chmod(0o700)
    (home / "lock").chmod(0o600)
