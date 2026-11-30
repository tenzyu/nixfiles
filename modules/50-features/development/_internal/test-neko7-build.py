import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest

CLI = Path(sys.argv.pop()).resolve()


class Jobs(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.home = Path(self.temp.name)
        self.root = self.home / ".local/state/neko7-build"
        self.env = dict(os.environ, HOME=str(self.home))
        bin = self.home / "bin"
        bin.mkdir()
        nix = bin / "nix"
        nix.write_text(
            "#!" + sys.executable + "\n"
            "import json, sys, time\n"
            "print(json.dumps(sys.argv[1:]), flush=True)\n"
            "if sys.argv[-1] == '.#hold':\n"
            "    time.sleep(120)\n"
            "sys.exit(7 if sys.argv[-1] == '.#fail' else 0)\n"
        )
        nix.chmod(0o700)
        self.env["PATH"] = str(bin) + os.pathsep + os.environ["PATH"]

    def call(self, *args, check=True):
        return subprocess.run(
            [sys.executable, str(CLI), *args], cwd=self.home, env=self.env,
            capture_output=True, text=True, check=check,
        )

    def submit(self, installable=".#default"):
        return self.call("submit", installable).stdout.strip()

    def phase(self, id):
        return json.loads(self.call("status", id).stdout)

    def wait_running(self, id):
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            log = self.root / "jobs" / id / "build.log"
            if self.phase(id)["state"] == "running" and log.exists() and log.stat().st_size:
                return
            time.sleep(0.05)
        self.fail("job did not enter running state")

    def worker(self):
        return subprocess.Popen(
            [sys.executable, str(CLI), "worker"], cwd=self.home, env=self.env,
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )

    def test_success_failure_and_queue(self):
        good = self.submit()
        bad = self.submit(".#fail")
        self.assertEqual(self.phase(good)["state"], "queued")
        self.call("worker")
        self.assertEqual(self.phase(good)["state"], "succeeded")
        self.assertEqual(self.phase(bad)["state"], "queued")
        self.call("worker")
        self.assertEqual(self.phase(bad)["state"], "failed")
        self.assertEqual(self.phase(bad)["exitCode"], 7)
        argv = json.loads(self.call("logs", good).stdout)
        self.assertIn(["sandbox", "true"], [argv[i:i+2] for i in range(len(argv))])
        self.assertIn(["sandbox-fallback", "false"], [argv[i:i+2] for i in range(len(argv))])

    def test_cancel_queued(self):
        id = self.submit()
        self.call("cancel", id)
        self.call("worker")
        self.assertEqual(self.phase(id)["state"], "cancelled")

    def test_cancel_running(self):
        id = self.submit(".#hold")
        worker = self.worker()
        try:
            self.wait_running(id)
            self.call("cancel", id)
            self.assertEqual(worker.wait(timeout=15), 0)
            self.assertEqual(self.phase(id)["state"], "cancelled")
        finally:
            if worker.poll() is None:
                worker.kill()
                worker.wait()

    def test_recover_interrupted(self):
        id = self.submit()
        job = self.root / "jobs" / id
        (job / "status.json").write_text('{"state":"running"}')
        (self.root / "active").write_text(id)
        self.call("recover")
        self.assertEqual(self.phase(id)["state"], "interrupted")
        self.assertFalse((self.root / "pending" / id).exists())
        self.call("recover")

    def test_recover_before_claim(self):
        id = self.submit()
        (self.root / "active").write_text(id)
        self.call("recover")
        self.assertEqual(self.phase(id)["state"], "queued")
        self.assertTrue((self.root / "pending" / id).exists())
        self.call("worker")
        self.assertEqual(self.phase(id)["state"], "succeeded")

    def test_invalid_request(self):
        self.assertNotEqual(self.call("submit", "--", "--option", check=False).returncode, 0)
        self.assertNotEqual(self.call("status", "../outside", check=False).returncode, 0)
        outside = subprocess.run(
            [sys.executable, str(CLI), "submit", ".#default"], cwd=self.home.parent,
            env=self.env, capture_output=True,
        )
        self.assertNotEqual(outside.returncode, 0)


if __name__ == "__main__":
    unittest.main()
