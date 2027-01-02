#!/usr/bin/env python3
"""Offline clipboard and launcher routing tests; never access a live session."""
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

SCRIPTS = Path(__file__).parent


class JayActions(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.root = Path(self.tmp.name)
        self.env = dict(os.environ, PATH=f"{self.root}:{os.environ['PATH']}",
                        XDG_RUNTIME_DIR=str(self.root), XDG_DATA_HOME=str(self.root / 'data'),
                        XDG_CURRENT_DESKTOP="jay", WAYLAND_DISPLAY="wayland-1",
                        FIXTURE=str(self.root))
        self.stub("cclip", """[[ "$*" == 'list rowid,preview' ]] || exit 7
[[ -z "${LIST_FAIL:-}" ]] || exit 1
cat "$FIXTURE/items" """)
        self.stub("rofi", """cat > "$FIXTURE/menu"
case "${PICK:-first}" in
  cancel) exit 1 ;;
  invalid) printf '999\\tinvalid\\n' ;;
  last) tail -n 1 "$FIXTURE/menu" ;;
  *) head -n 1 "$FIXTURE/menu" ;;
esac""")
        self.stub("jay", """printf '%s\\n' "$@" > "$FIXTURE/jay-calls"
[[ -z "${RESTORE_FAIL:-}" ]]""")
        self.env.update(terminal=str(self.root / "configured-terminal"), ime_remote="",
                        NIXFILES_JAY_CONFIG_DIR=str(self.root / "Jay config"))
        self.stub("configured-terminal", 'printf "%s\\n" "$@" > "$FIXTURE/terminal"')
        self.stub("notify-send", 'printf "%s\\n" "$*" >> "$FIXTURE/notices"')

    def stub(self, name, script):
        path = self.root / name
        path.write_text(f"#!{shutil.which('bash')}\n{script}\n")
        path.chmod(0o755)

    def picker(self, rows, **env):
        (self.root / "items").write_text(rows)
        return subprocess.run(["bash", "-euo", "pipefail", str(SCRIPTS / "cclip-picker.sh")],
                              env=dict(self.env, **env), capture_output=True, text=True)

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

    def test_selected_desktop_actions(self):
        script = self.root / "actions.sh"
        script.write_text("scope_prefix=()\n" + (SCRIPTS / "rofi-actions.sh").read_text())
        self.stub("fcitx5-remote", "exit 42")
        self.stub("configured-ime", 'printf "%s\\n" "$@" > "$FIXTURE/ime"')

        def run(mode, **env):
            subprocess.run(["bash", "-euo", "pipefail", str(script), mode],
                           env=dict(self.env, PICK="last", **env), check=True)

        run("custom", terminal="")
        self.assertFalse((self.root / "menu").exists())
        run("desktop", JAY_CONFIG_DIR="/wrong")
        self.assertEqual((self.root / "jay-calls").read_text().splitlines(),
                         ["--config-dir", self.env["NIXFILES_JAY_CONFIG_DIR"], "config", "open-dir"])
        run("desktop", ime_remote=str(self.root / "configured-ime"))
        self.assertEqual((self.root / "ime").read_text(), "-t\n")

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
                          self.env["terminal"], "--working-directory", str(checkout)])


if __name__ == "__main__":
    unittest.main()
