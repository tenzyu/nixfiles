import pathlib
import subprocess
import sys
import tempfile

validator = sys.argv[1]


def service(root, scope, name, executable):
    directory = root / "share/dbus-1" / ("system-services" if scope == "system" else "services")
    directory.mkdir(parents=True, exist_ok=True)
    (directory / (name + ".service")).write_text(
        f"[D-BUS Service]\nName={name}\nExec={executable}\n"
    )


def policy(root):
    path = root / "share/dbus-1/system.d/example.conf"
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text("<busconfig/>")


with tempfile.TemporaryDirectory() as temp:
    root = pathlib.Path(temp)
    old, a, b, c, missing_policy = [root / n for n in ("old", "a", "b", "c", "missing-policy")]
    for path in (old, a):
        service(path, "session", "org.example.Shared", "/bin/true")
        policy(path)
    service(a, "system", "org.example.Shared", "/bin/false")
    service(b, "session", "org.example.Shared", "/bin/true")
    service(c, "session", "org.example.Shared", "/bin/false")
    service(missing_policy, "session", "org.example.Shared", "/bin/true")

    def check(roots, error=None):
        result = subprocess.run(
            [sys.executable, validator, str(old), *map(str, roots)],
            capture_output=True,
            text=True,
            check=False,
        )
        if error is None:
            assert result.returncode == 0, result.stderr
        else:
            assert result.returncode != 0 and error in result.stderr, result.stdout + result.stderr

    check([a])
    check([a, b], "duplicate activation")
    check([c], "changed activation")
    check([], "missing activation")
    check([missing_policy], "missing policy")
    # The declaration's filename does not define its D-Bus Name.
    (b / "share/dbus-1/services/org.example.Shared.service").rename(
        b / "share/dbus-1/services/another.service"
    )
    check([a, b], "duplicate activation")
    print("D-Bus activation contract fixtures passed")
