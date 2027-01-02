"""Exercise launcher storage with synthetic programs, never a desktop socket."""

import fcntl
import os
from pathlib import Path
import subprocess
import sys
import tempfile

SCRIPTS = Path(__file__).parent
PROBE = """
import os
from pathlib import Path
import sys

if "NIXFILES_CCLIP_DB" in os.environ:
    print(Path(os.environ["NIXFILES_CCLIP_DB"]).resolve())
print(*sys.argv[1:], sep="\\n")
"""


def main():
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        data = root / "data with spaces"
        private = data / "nixfiles-cclip"
        legacy = data / "cclip"
        legacy.mkdir(parents=True, mode=0o755)
        original = legacy.stat()
        victim = root / "existing history"
        victim.write_text("keep")
        (legacy / "capture.lock").symlink_to(victim)
        (legacy / "db.sqlite3").symlink_to(victim)
        for name in ("cclip", "cclipd"):
            probe = root / name
            probe.write_text(f"#!{sys.executable}\n" + PROBE)
            probe.chmod(0o700)

        def run(command, success=True):
            result = subprocess.run(command, capture_output=True, text=True, timeout=5,
                                    env=dict(HOME=tmp, XDG_DATA_HOME=str(data), PATH=tmp))
            assert (result.returncode == 0) == success, result
            if not success:
                assert not result.stdout, result
            return result.stdout.splitlines()

        launch = [sys.executable, "-I", str(SCRIPTS / "launch.py")]
        daemon = launch + [str(root / "cclipd")]
        client = launch + [str(root / "cclip")]
        db = private / "db.sqlite3"
        assert run(daemon + ["-c", "512"]) == [str(db), "-c", "512"]
        assert private.stat().st_mode & 0o777 == 0o700
        assert legacy.stat() == original
        assert not (private / "capture.lock").exists()
        lock = os.open(private, os.O_RDONLY | os.O_DIRECTORY)
        try:
            fcntl.flock(lock, fcntl.LOCK_EX)
            assert not run(daemon)
            assert run(client + ["list", "rowid,preview"]) == [str(db), "list", "rowid,preview"]
            assert run(client + ["copy", "42"]) == [str(db), "copy", "42"]
        finally:
            os.close(lock)

        args = run([sys.argv[1], "-euo", "pipefail", str(SCRIPTS / "cclip-start.sh")])
        assert args[:4] == ["-c", "512", "-P", "160"]
        assert "-p" not in args and "-S" not in args

        for name in ("db.sqlite3", "db.sqlite3-journal", "db.sqlite3-wal", "db.sqlite3-shm"):
            entry = private / name
            entry.symlink_to(victim)
            run(daemon, False)
            run(client, False)
            entry.unlink()
            entry.hardlink_to(victim)
            run(client, False)
            entry.unlink()
        private.chmod(0o755)
        run(daemon, False)
        assert private.stat().st_mode & 0o777 == 0o755
        private.rmdir()
        private.symlink_to(legacy)
        run(client, False)
        private.unlink()
        data.rename(root / "original")
        data.symlink_to(root / "original")
        run(daemon, False)
        assert not private.exists()
        assert victim.read_text() == "keep"


if __name__ == "__main__":
    main()
