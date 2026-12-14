"""Check the generated late path units using systemd's transaction solver.

No host manager, mounts, credentials or running services are touched.
Only the surrounding boot/seed/storage graph is a synthetic fixture.
"""
import configparser
import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile

units = json.loads(Path(sys.argv[1]).read_text())
expected = {
    "neko7-mcp-build.path",
    "neko7-mcp-exec.path",
    "neko7-mcp-exec-loopback.path",
    "neko7-mcp-exec-benchmark.path",
}
assert expected <= set(units), units.keys()
# Assert the generated fragments in the hermetic build sandbox as well.
storage = {r"var-lib-neko7\x2dmcp\x2droot.mount", r"var-lib-neko7\x2dmcp.mount"}
prerequisites = storage | {"sysinit.target", "neko7-mcp-seed.service"}
for name, text in sorted(units.items()):
    cfg = configparser.ConfigParser(interpolation=None)
    cfg.read_string(text)
    unit = cfg["Unit"]
    assert not unit.getboolean("DefaultDependencies"), name
    assert prerequisites <= set(unit["After"].split()), name
    assert prerequisites <= set(unit["Requires"].split()), name
    assert storage <= set(unit["BindsTo"].split()), name
    before = set(unit["Before"].split())
    assert "paths.target" not in before and "shutdown.target" in before, name
    assert "shutdown.target" in unit["Conflicts"].split(), name
    assert cfg["Path"]["Unit"] == name.removesuffix(".path") + ".service", name
    assert "/pending/" in cfg["Path"]["PathExistsGlob"], name
    assert cfg["Path"]["PathExists"].endswith("/active"), name
    print("Generated unit contract:", name, flush=True)
if sys.argv[2] == "--static":
    sys.exit(0)

cycle_markers = ("ordering cycle", "cyclic ordering", "deleted to break")

with tempfile.TemporaryDirectory() as tmp:
    root = Path(tmp)

    def put(name, text):
        (root / name).write_text(text)

    for name in ("sysinit.target", "paths.target", "shutdown.target",
                 "slices.target", "umount.target"):
        put(name, "[Unit]\nDefaultDependencies=no\n")
    put("basic.target", "[Unit]\nDefaultDependencies=no\n"
        "Requires=sysinit.target\nWants=paths.target\n"
        "After=sysinit.target paths.target\n")
    service = "[Service]\nType=oneshot\nExecStart=" + sys.argv[3] + "\n"
    put("neko7-mcp-seed.service", "[Unit]\nAfter=basic.target\n"
        + service + "RemainAfterExit=yes\n")
    for path in ("/var/lib/neko7-mcp-root", "/var/lib/neko7-mcp"):
        name = path[1:].replace("-", r"\x2d").replace("/", "-") + ".mount"
        put(name, "[Unit]\nDefaultDependencies=no\n[Mount]\n"
            "What=tmpfs\nWhere=" + path + "\nType=tmpfs\n")
    for name, text in units.items():
        put(name, text)
        put(name.removesuffix(".path") + ".service", service)
        assert "DefaultDependencies=false" in text, name
        assert "Before=shutdown.target" in text, name
        assert "Conflicts=shutdown.target" in text, name

    def verify():
        return subprocess.run(
            [sys.argv[2], "verify", "--man=no", str(root / "basic.target"),
             str(root / "listener.service")],
            env={**os.environ, "SYSTEMD_UNIT_PATH": tmp, "SYSTEMD_LOG_LEVEL": "info"},
            text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
            timeout=30,
        )

    def cyclic(output):
        return any(marker in output for marker in cycle_markers)

    # A mutation of each actual watcher must be caught, even when systemd
    # returns zero after deleting a job from the transaction.
    for name, text in sorted(units.items()):
        put("listener.service", "[Unit]\nRequires=" + name
            + "\nAfter=" + name + "\n" + service)
        put(name, text.replace("DefaultDependencies=false\n", "", 1))
        broken = verify()
        assert cyclic(broken.stdout), (name, broken.returncode, broken.stdout)
        print("Detected original cycle:", name, flush=True)
        put(name, text)
        fixed = verify()
        assert fixed.returncode == 0 and not cyclic(fixed.stdout), (
            name, fixed.returncode, fixed.stdout)
        print("Verified corrected transaction:", name, flush=True)

    all_paths = " ".join(sorted(units))
    put("listener.service", "[Unit]\nRequires=" + all_paths
        + "\nAfter=" + all_paths + "\n" + service)
    fixed = verify()
    assert fixed.returncode == 0 and not cyclic(fixed.stdout), fixed.stdout
    print(f"All {len(units)} watchers: acyclic transaction", flush=True)
