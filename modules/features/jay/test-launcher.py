"""Exercise the packaged CLI and a VT launcher with a probe in place of the compositor."""
from pathlib import Path
import pty
import subprocess
import sys
import tempfile

engine, launcher, config, probe, probe_config = sys.argv[1:]
toml = Path(config, "config.toml")
assert sorted(Path(config).iterdir()) == [toml]
assert toml.is_file() and toml.read_bytes()

fixture = tempfile.TemporaryDirectory()
root = Path(fixture.name)
home = root / "conflicting home"
env = dict(PATH="", HOME=str(home), XDG_DATA_HOME=str(home / "data"),
           XDG_CONFIG_HOME=str(home / "configuration"), JAY_CONFIG_DIR=str(home / "override"),
           NIXFILES_JAY_CONFIG_DIR=str(home / "wrong"))
master, tty = pty.openpty()


def launch(stdin, **changes):
    return subprocess.run([probe, "--backends", "two words", ""], stdin=stdin,
                          env=dict(env, **changes), capture_output=True)


def exercise():
    for args in (["version"], ["run", "--help"], ["config", "path"]):
        output = subprocess.check_output([engine, "--config-dir", config, *args], env=env)
        if args == ["config", "path"]:
            assert output.decode().strip() == str(toml)
    blocked = subprocess.run([launcher], stdin=subprocess.DEVNULL, env=env, capture_output=True)
    assert blocked.returncode == 1 and b"local text VT" in blocked.stderr
    for key in ("SSH_CONNECTION", "WAYLAND_DISPLAY", "DISPLAY"):
        denied = launch(tty, **{key: "present"})
        assert denied.returncode == 1 and b"local text VT" in denied.stderr
    started = launch(tty)
    assert started.returncode == 0, started.stderr
    assert started.stdout.decode().split("\0") == [
        "--config-dir", probe_config, "run", "--backends", "two words", "",
        str(home), env["XDG_CONFIG_HOME"], env["XDG_DATA_HOME"], "wayland", probe_config, "",
    ]


exercise()
assert not home.exists()
managed = root / "managed files"
managed.mkdir()
for name in ("config.toml", "config.so", "jay.env"):
    target = managed / name
    target.write_text("conflicting user file")
    target.chmod(0o400)
for directory in (home / ".config/jay", home / "configuration/jay"):
    directory.mkdir(parents=True)
    for target in managed.iterdir():
        (directory / target.name).symlink_to(target)
(home / "override").symlink_to(managed)
(home / "data/jay/db").mkdir(parents=True)
(home / "data/jay/db/db.sqlite").write_text("existing database")
(home / "data/nixfiles-jay").symlink_to(home / "data/jay")


def snapshot():
    files = {}
    for path in root.rglob("*"):
        stat = path.lstat()
        content = path.read_bytes() if path.is_file() else None
        files[path] = (stat.st_ino, stat.st_mode, stat.st_ctime_ns, content)
    return files


for mode in (0o700, 0o500):
    home.chmod(mode)
    before = snapshot()
    exercise()
    assert before == snapshot()
home.chmod(0o700)
fixture.cleanup()
