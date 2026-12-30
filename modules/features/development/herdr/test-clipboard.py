import fcntl
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import time
import unittest


class ClipboardFallback(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        self.env = dict(os.environ, XDG_CURRENT_DESKTOP="jay", WAYLAND_DISPLAY="wayland-1")
        copy = self.root / "wl-copy"
        copy.write_text(f"#!{shutil.which('bash')}\ncat\n")
        copy.chmod(0o755)
        self.shim = self.root / "shim"
        self.render_shim(Path(sys.executable).resolve(), copy)

    def render_shim(self, executable, wl_copy):
        template = Path(__file__).parent / "integrations" / "herdr-wl-copy.sh"
        self.shim.write_text(template.read_text()
                             .replace("@HERDR@", str(executable))
                             .replace("@HERDR_DIR@", str(executable.parent))
                             .replace("@READLINK@", "readlink")
                             .replace("@WL_COPY@", str(wl_copy)))

    def shim_call(self, args, **env):
        return subprocess.run(["bash", str(self.shim), *args], input="test",
                              text=True, capture_output=True, env=dict(self.env, **env))

    def test_scoped_osc52_fallback(self):
        args = ["--type", "text/plain;charset=utf-8"]
        result = self.shim_call(args)
        self.assertEqual((result.returncode, result.stdout), (1, ""))
        for result in (self.shim_call(args, XDG_CURRENT_DESKTOP="other"),
                       self.shim_call(args, WAYLAND_DISPLAY=""),
                       self.shim_call(["--type", "image/png"])):
            self.assertEqual((result.returncode, result.stdout), (0, "test"))
        self.shim.write_text(self.shim.read_text().replace(
            str(Path(sys.executable).resolve()), "/not-herdr"))
        result = self.shim_call(args)
        self.assertEqual((result.returncode, result.stdout), (0, "test"))

    def run_shim_with_herdr_parent(self, executable):
        self.render_shim(executable, "true")
        read, write = os.pipe()
        os.write(write, b"x" * fcntl.fcntl(write, fcntl.F_SETPIPE_SZ, 4096))
        status, report = os.pipe()
        pid = os.fork()
        if not pid:
            os.close(status)
            if not os.fork():
                os.close(write)
                parent = Path(f"/proc/{os.getppid()}/exe")
                for _ in range(500):
                    if parent.resolve().name in ("herdr", ".herdr-wrapped"):
                        break
                    time.sleep(.01)
                os.dup2(report, 1)
                os.execvpe("bash", ["bash", "-c", """trap 'printf %s "$?"' EXIT
source "$0" """, str(self.shim), "--type", "text/plain;charset=utf-8"], self.env)
            os.dup2(write, 1)
            os.execv(executable, [str(executable), "completion", "zsh"])
        os.close(write)
        os.close(report)
        result = os.read(status, 10)
        os.close(status)
        while os.read(read, 65536):
            pass
        os.close(read)
        self.assertEqual(os.waitpid(pid, 0)[1], 0)
        return result

    def test_real_herdr_parent(self):
        stock = Path(os.environ["HERDR"])
        self.assertEqual(self.run_shim_with_herdr_parent(stock), b"1")

        wrapped = self.root / ".herdr-wrapped"
        shutil.copyfile(stock, wrapped)
        wrapped.chmod(0o755)
        wrapper = self.root / "herdr"
        wrapper.write_text(f'#!{shutil.which("bash")}\nexec "{wrapped}" "$@"\n')
        wrapper.chmod(0o755)
        self.assertEqual(self.run_shim_with_herdr_parent(wrapper), b"1")


if __name__ == "__main__":
    unittest.main()
