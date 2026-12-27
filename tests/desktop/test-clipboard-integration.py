#!/usr/bin/env python3
"""Offline clipboard and launcher routing tests; never access a live session."""
import fcntl
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

SCRIPTS = Path(sys.argv.pop(1))


class ClipboardIntegration(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.env = dict(os.environ, PATH=f"{self.root}:{os.environ['PATH']}",
                        XDG_RUNTIME_DIR=str(self.root), XDG_DATA_HOME=str(self.root / 'data'),
                        XDG_CURRENT_DESKTOP="jay", WAYLAND_DISPLAY="wayland-1",
                        FIXTURE=str(self.root))
        self.stub("wl-copy-real", "cat")
        self.shim = self.root / "shim"
        self.shim.write_text((SCRIPTS / "herdr-wl-copy.sh").read_text()
                             .replace("@HERDR@", str(Path(sys.executable).resolve()))
                             .replace("@READLINK@", "readlink")
                             .replace("@WL_COPY@", str(self.root / "wl-copy-real")))
        self.stub("cclip", """[[ "$*" == 'list rowid,preview' ]] || exit 7
[[ -z "${LIST_FAIL:-}" ]] || exit 1
cat "$FIXTURE/items" """)
        self.stub("cclipd", 'printf "%s\\n" "$@" > "$FIXTURE/daemon-args"')
        self.stub("rofi", """cat > "$FIXTURE/menu"
case "${PICK:-first}" in
  cancel) exit 1 ;;
  invalid) printf '999\\tinvalid\\n' ;;
  last) tail -n 1 "$FIXTURE/menu" ;;
  *) head -n 1 "$FIXTURE/menu" ;;
esac""")
        self.stub("jay", """printf '%s\\n' "$@" > "$FIXTURE/jay-calls"
[[ -z "${RESTORE_FAIL:-}" ]]""")
        self.stub("alacritty", 'printf "%s\\n" "$@" > "$FIXTURE/terminal"')
        self.stub("notify-send", 'printf "%s\\n" "$*" >> "$FIXTURE/notices"')

    def stub(self, name, script):
        path = self.root / name
        path.write_text(f"#!{shutil.which('bash')}\n{script}\n")
        path.chmod(0o755)

    def shim_call(self, args, **env):
        return subprocess.run(["bash", str(self.shim), *args], input="test",
                              text=True, capture_output=True, env=dict(self.env, **env))

    def picker(self, rows, **env):
        (self.root / "items").write_text(rows)
        return subprocess.run(["bash", "-euo", "pipefail", str(SCRIPTS / "cclip-picker.sh")],
                              env=dict(self.env, **env), capture_output=True, text=True)

    def test_scoped_osc52_fallback(self):
        args = ["--type", "text/plain;charset=utf-8"]
        result = self.shim_call(args)
        self.assertEqual((result.returncode, result.stdout), (1, ""))
        for result in (self.shim_call(args, XDG_CURRENT_DESKTOP="other"),
                       self.shim_call(args, WAYLAND_DISPLAY=""),
                       self.shim_call(["--type", "image/png"])):
            self.assertEqual((result.returncode, result.stdout), (0, "test"))
        # A normal pane process using the exact same args must not be masked.
        self.shim.write_text(self.shim.read_text().replace(
            str(Path(sys.executable).resolve()), "/not-herdr"))
        result = self.shim_call(args)
        self.assertEqual((result.returncode, result.stdout), (0, "test"))

    def test_restore(self):
        result = self.picker("1\t日本語\n2\tabcdefghijklmnopqrstuvwxyz1234\n", PICK="last")
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.root / "jay-calls").read_text(), "run-privileged\ncclip\ncopy\n2\n")

    def test_cancel_and_invalid(self):
        self.assertEqual(self.picker("1\ttext\n", PICK="cancel").returncode, 0)
        self.assertEqual(self.picker("1\ttext\n", PICK="invalid").returncode, 1)
        self.assertFalse((self.root / "jay-calls").exists())

    def test_empty_and_failure(self):
        self.assertEqual(self.picker("").returncode, 0)
        self.assertEqual(self.picker("1\ttext\n", LIST_FAIL="1").returncode, 1)
        self.assertFalse((self.root / "jay-calls").exists())
        self.assertEqual(self.picker("1\ttext\n", RESTORE_FAIL="1").returncode, 1)

    def test_repeated_start_is_noop(self):
        directory = self.root / "data" / "cclip"
        directory.mkdir(parents=True)
        with (directory / "capture.lock").open("w") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
            result = subprocess.run(["bash", "-euo", "pipefail", str(SCRIPTS / "cclip-start.sh")],
                                    env=self.env, capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertFalse((self.root / "daemon-args").exists())

    def test_private_daemon_directory(self):
        result = subprocess.run(["bash", "-euo", "pipefail", str(SCRIPTS / "cclip-start.sh")],
                                env=self.env, capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.root / "data" / "cclip").stat().st_mode & 0o777, 0o700)
        args = (self.root / "daemon-args").read_text().splitlines()
        self.assertEqual(args[:4], ["-c", "512", "-P", "160"])
        self.assertNotIn("-p", args)
        self.assertNotIn("-S", args)

    def test_screenshot_commit_boundary(self):
        self.stub("still", '''[[ "$#" == 2 && "$1" == -c ]] || exit 7
[[ "${FREEZE_FAIL:-0}" != 1 ]] || exit 1
export FROZEN=1
exec sh -c "$2"''')
        self.stub("slurp", '''[[ "${FROZEN:-0}" == 1 ]] || exit 7
[[ "${CANCEL:-0}" != 1 ]] || exit 1
[[ "${EMPTY_SELECTION:-0}" != 1 ]] || exit 0
printf "0,0 20x20"''')
        self.stub("grim", '''case "${FROZEN:-0}" in
  1) [[ "$#" == 3 && "$1" == -g && "$2" == "0,0 20x20" && "$3" == - ]] || exit 7 ;;
  0) [[ "$#" == 1 && "$1" == - ]] || exit 7 ;;
  *) exit 7 ;;
esac
[[ "${EMPTY_CAPTURE:-0}" != 1 ]] || exit 0
printf "image"
[[ "${CAPTURE_FAIL:-0}" != 1 ]]''')
        self.stub("wl-copy", '[[ "$*" == "--type image/png" ]] || exit 7; cat > "$FIXTURE/selection"')
        selection = self.root / "selection"
        selection.write_text("incumbent")
        def capture(mode, **env):
            return subprocess.run(["bash", str(SCRIPTS / "jay-screenshot.sh"), mode],
                                  env=dict(self.env, **env), capture_output=True)
        for env in ({"CANCEL": "1"}, {"EMPTY_SELECTION": "1"}):
            self.assertEqual(capture("area", **env).returncode, 0)
            self.assertEqual(selection.read_text(), "incumbent")
            self.assertEqual(list(self.root.glob("jay-screenshot.*")), [])
        self.assertNotEqual(capture("area", FREEZE_FAIL="1").returncode, 0)
        self.assertEqual(selection.read_text(), "incumbent")
        self.assertEqual(list(self.root.glob("jay-screenshot.*")), [])
        for mode in ("area", "full"):
            for env in ({"CAPTURE_FAIL": "1"}, {"EMPTY_CAPTURE": "1"}):
                self.assertNotEqual(capture(mode, **env).returncode, 0)
                self.assertEqual(selection.read_text(), "incumbent")
                self.assertEqual(list(self.root.glob("jay-screenshot.*")), [])
        for mode in ("area", "full"):
            result = capture(mode)
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(selection.read_text(), "image")
            self.assertEqual(list(self.root.glob("jay-screenshot.*")), [])
        self.assertEqual(capture("invalid").returncode, 64)
        self.assertEqual(list(self.root.glob("jay-screenshot.*")), [])

    def test_native_screenshot_commit_boundary(self):
        self.stub("jay", """[[ "$1" == screenshot && "$2" == --format && "$3" == png && "$#" == 4 ]] || exit 7
[[ "${CAPTURE_FAIL:-0}" != 1 ]] || exit 1
[[ "${EMPTY_CAPTURE:-0}" != 1 ]] || exit 0
printf native-image > "$4" """.replace(chr(92)+chr(36),chr(36)))
        self.stub("wl-copy", '[[ "$*" == "--type image/png" ]] || exit 7; cat > "$FIXTURE/selection"')
        selection = self.root / "selection"
        selection.write_text("incumbent")
        def capture(**env):
            return subprocess.run(["bash", str(SCRIPTS / "jay-native-screenshot.sh")],
                                  env=dict(self.env, **env), capture_output=True)
        for env in ({"CAPTURE_FAIL": "1"}, {"EMPTY_CAPTURE": "1"}):
            self.assertNotEqual(capture(**env).returncode, 0)
            self.assertEqual(selection.read_text(), "incumbent")
            self.assertEqual(list(self.root.glob("jay-native-screenshot.*")), [])
        result = capture()
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual(selection.read_text(), "native-image")
        self.assertEqual(list(self.root.glob("jay-native-screenshot.*")), [])

    def test_launcher_modes(self):
        script = self.root / "actions.sh"
        script.write_text("scope_prefix=()\n" + (SCRIPTS / "rofi-actions.sh").read_text())
        checkout = self.root / "custom checkout"
        checkout.mkdir()
        self.env["NIXFILES_FLAKE_PATH"] = str(checkout)
        for mode, env in [
            ("custom", {}),
            ("desktop", {}),
        ]:
            result = subprocess.run(["bash", "-euo", "pipefail", str(script), mode],
                                    env=dict(self.env, **env), capture_output=True, text=True)
            self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.root / "terminal").read_text().splitlines(),
                         ["--working-directory", str(checkout)])
        self.assertEqual((self.root / "jay-calls").read_text(), "control-center\n")
        # A nonexistent checkout must not appear as an action.
        (self.root / "menu").unlink()
        self.stub("btop", "true")
        result = subprocess.run(["bash", "-euo", "pipefail", str(script), "custom"],
                                env=dict(self.env, NIXFILES_FLAKE_PATH=str(self.root / "missing")),
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertNotIn("Nixfiles", (self.root / "menu").read_text())
        self.assertEqual((self.root / "terminal").read_text().splitlines(), ["-e", "btop"])

    def test_scoped_launcher_preserves_argv(self):
        self.stub("app2unit", 'printf "%s\\n" "$@" > "$FIXTURE/scoped-argv"')
        script = self.root / "actions.sh"
        script.write_text("scope_prefix=(app2unit -t scope -s app.slice -C --)\n"
                          + (SCRIPTS / "rofi-actions.sh").read_text())
        checkout = self.root / "checkout with spaces"
        checkout.mkdir()
        result = subprocess.run(["bash", "-euo", "pipefail", str(script), "custom"],
                                env=dict(self.env, NIXFILES_FLAKE_PATH=str(checkout)),
                                capture_output=True, text=True)
        self.assertEqual(result.returncode, 0, result.stderr)
        self.assertEqual((self.root / "scoped-argv").read_text().splitlines(),
                         ["-t", "scope", "-s", "app.slice", "-C", "--",
                          "alacritty", "--working-directory", str(checkout)])


if __name__ == "__main__":
    unittest.main()
