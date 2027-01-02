import fcntl
import os
from pathlib import Path
import subprocess
import sys
import tempfile

browser, theme, *args = sys.argv[1:]


def initialize(root):
    profile = root / "default"
    profile.mkdir()
    if theme:
        storage = profile / "browser-extension-data/FirefoxColor@mozilla.com/storage.js"
        storage.parent.mkdir(parents=True)
        storage.write_bytes(Path(theme).read_bytes())
    (root / "profiles.ini").write_text(
        "[General]\nStartWithLastProfile=1\nVersion=2\n"
        "[Profile0]\nName=default\nPath=default\nIsRelative=1\nDefault=1\n"
    )
    (root / ".nixfiles-firefox").touch(exist_ok=False)


def persistent_root():
    state = Path(os.environ.get("XDG_STATE_HOME", ""))
    if not state.is_absolute():
        state = Path.home() / ".local/state"
    root = state / "nixfiles-firefox"
    if root.resolve() != root:
        raise ValueError("Firefox state path contains a symlink")
    root.mkdir(mode=0o700, parents=True, exist_ok=True)
    owner = root.stat()
    if owner.st_uid != os.getuid() or owner.st_mode & 0o022:
        raise ValueError("Unsafe Firefox state directory ownership or permissions")
    # Serialize first launches and never seed an existing application directory.
    lock = os.open(root, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        fcntl.flock(lock, fcntl.LOCK_EX)
        data = root / "browser"
        try:
            data.mkdir()
        except FileExistsError:
            marker = data / ".nixfiles-firefox"
            profile = data / "default"
            if (
                data.is_symlink()
                or data.stat().st_uid != os.getuid()
                or data.stat().st_mode & 0o077
                or profile.is_symlink()
                or not profile.is_dir()
                or not os.access(profile, os.W_OK | os.X_OK)
                or marker.is_symlink()
                or not marker.is_file()
            ):
                raise ValueError("Unmanaged Firefox data directory")
        else:
            initialize(data)
        return data
    finally:
        os.close(lock)


def launch(data, temporary=False):
    os.environ["MOZ_APP_DATA"] = str(data)
    command = [browser]
    if not any(
        arg.startswith("-")
        and arg.lower().lstrip("-") in {"p", "profilemanager", "profile"}
        for arg in args
    ):
        command.extend(["-profile", str(data / "default")])
    command.extend(args)
    if temporary:
        sys.exit(subprocess.call(command))
    os.execv(browser, command)


os.umask(0o077)
try:
    data = persistent_root()
except (OSError, ValueError) as error:
    print(f"Firefox is using a temporary profile: {error}", file=sys.stderr)
    with tempfile.TemporaryDirectory(prefix="firefox-") as temporary:
        data = Path(temporary)
        initialize(data)
        launch(data, temporary=True)
else:
    launch(data)
