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

    def test_idempotent_submit_and_repair(self):
        id = "a" * 32
        cmd = ("submit", "--id", id, ".#default")
        self.assertEqual(self.call(*cmd).stdout.strip(), id)
        (self.root / "pending" / id).unlink()
        self.assertEqual(self.phase(id)["state"], "unpublished")
        self.assertEqual(self.call(*cmd).stdout.strip(), id)
        self.call("worker")
        self.assertEqual(self.phase(id)["state"], "succeeded")
        self.assertEqual(self.call(*cmd).stdout.strip(), id)
        self.call("worker")
        self.assertEqual(len(self.call("logs", id).stdout.splitlines()), 1)
        self.assertNotEqual(self.call("submit", "--id", id, ".#fail", check=False).returncode, 0)

    def test_persisted_request_rejects_mixed_modes(self):
        id = self.submit()
        request = self.root / "jobs" / id / "request.json"
        record = json.loads(request.read_text())
        record["argv"] = ["true"]
        request.write_text(json.dumps(record))
        self.call("worker")
        self.assertEqual(self.phase(id)["state"], "failed")
        self.assertEqual(self.phase(id)["exitCode"], 1)
        self.assertIn("expected one Nix installable", self.call("logs", id).stdout)

    def test_invalid_request(self):
        self.assertNotEqual(self.call("submit", "--", "--option", check=False).returncode, 0)
        self.assertNotEqual(self.call("status", "../outside", check=False).returncode, 0)
        outside = subprocess.run(
            [sys.executable, str(CLI), "submit", ".#default"], cwd=self.home.parent,
            env=self.env, capture_output=True,
        )
        self.assertNotEqual(outside.returncode, 0)


class Execution(Jobs):
    # Exercise the same engine through a different CLI and state directory.
    def setUp(self):
        super().setUp()
        self.root = self.home / ".local/state/neko7-exec"

    def call(self, *args, check=True):
        return super().call("--exec", *args, check=check)

    def complete(self):
        self.call("worker")
        self.call("recover")

    def submit(self, *argv):
        return self.call("submit", "--", *argv).stdout.strip()

    def worker(self):
        return subprocess.Popen(
            [sys.executable, str(CLI), "--exec", "worker"], cwd=self.home,
            env=self.env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )

    def test_success_failure_and_queue(self):
        good = self.submit(sys.executable, "-c", "print('日本語')")
        bad = self.submit(sys.executable, "-c", "import sys; print('err', file=sys.stderr); sys.exit(17)")
        self.complete()
        self.assertEqual(self.phase(good)["exitCode"], 0)
        self.assertEqual(self.call("logs", good).stdout, "日本語\n")
        self.assertEqual(self.phase(bad)["state"], "queued")
        self.complete()
        self.assertEqual(self.phase(bad)["exitCode"], 17)
        self.assertEqual(self.call("logs", bad, "--stream", "stderr").stdout, "err\n")
        self.assertFalse((self.home / ".local/state/neko7-build").exists())

    def test_cancel_queued(self):
        id = self.submit(sys.executable, "-c", "raise AssertionError('must not run')")
        self.call("cancel", id)
        self.complete()
        self.assertEqual(self.phase(id)["state"], "cancelled")

    def test_cancel_running(self):
        id = self.submit(sys.executable, "-u", "-c", "import time; print('ready'); time.sleep(120)")
        worker = self.worker()
        try:
            deadline = time.monotonic() + 10
            log = self.root / "jobs" / id / "stdout.log"
            while not (log.exists() and log.stat().st_size):
                self.assertLess(time.monotonic(), deadline)
                time.sleep(0.05)
            self.call("cancel", id)
            self.assertEqual(worker.wait(timeout=15), 0)
            self.assertEqual(self.phase(id)["state"], "finishing")
            self.call("recover")
            self.assertEqual(self.phase(id)["state"], "cancelled")
            self.assertEqual(self.phase(id)["signal"], 15)
        finally:
            if worker.poll() is None:
                worker.kill()
                worker.wait()

    def test_recover_interrupted(self):
        id = self.submit(sys.executable, "-c", "pass")
        job = self.root / "jobs" / id
        (job / "status.json").write_text('{"state":"running"}')
        (self.root / "active").write_text(id)
        self.call("recover")
        self.assertEqual(self.phase(id)["state"], "interrupted")
        self.assertFalse((self.root / "pending" / id).exists())

    def test_recover_before_claim(self):
        id = self.submit(sys.executable, "-c", "pass")
        (self.root / "active").write_text(id)
        self.call("recover")
        self.assertEqual(self.phase(id)["state"], "queued")
        self.complete()
        self.assertEqual(self.phase(id)["state"], "succeeded")

    def test_persisted_request_rejects_mixed_modes(self):
        id = self.submit(sys.executable, "-c", "print('unexpected execution')")
        request = self.root / "jobs" / id / "request.json"
        record = json.loads(request.read_text())
        record["installable"] = ".#default"
        request.write_text(json.dumps(record))
        self.complete()
        self.assertEqual(self.phase(id)["state"], "failed")
        self.assertIsNone(self.phase(id)["exitCode"])
        self.assertIn("expected nonempty command argv", self.call("logs", id, "--stream", "stderr").stdout)
        self.assertFalse((self.root / "jobs" / id / "stdout.log").exists())

    def test_invalid_request(self):
        self.assertNotEqual(self.call("submit", check=False).returncode, 0)
        self.assertNotEqual(self.call("status", "../outside", check=False).returncode, 0)
        self.assertNotEqual(self.call("submit", "--id", "bad", "--", "true", check=False).returncode, 0)

    def test_idempotent_submit_and_repair(self):
        id = "a" * 32
        cmd = ("submit", "--id", id, "--", sys.executable, "-c", "print('once')")
        self.assertEqual(self.call(*cmd).stdout.strip(), id)
        (self.root / "pending" / id).unlink()
        self.assertEqual(self.phase(id)["state"], "unpublished")
        self.assertEqual(self.call(*cmd).stdout.strip(), id)
        self.complete()
        self.assertEqual(self.call(*cmd).stdout.strip(), id)
        self.complete()
        self.assertEqual(self.call("logs", id).stdout, "once\n")
        self.assertNotEqual(self.call("submit", "--id", id, "--", "false", check=False).returncode, 0)

    def test_finalize_after_cleanup(self):
        id = self.submit(sys.executable, "-c", "print('done')")
        self.call("worker")
        self.assertEqual(self.phase(id)["state"], "finishing")
        self.assertEqual(self.phase(id)["outcome"], "succeeded")
        self.assertTrue((self.root / "active").exists())
        self.call("recover")
        self.assertEqual(self.phase(id)["state"], "succeeded")
        self.assertNotIn("outcome", self.phase(id))
        self.assertFalse((self.root / "active").exists())
        self.call("recover")
        self.assertEqual(self.phase(id)["state"], "succeeded")

    def test_spawn_failure_and_discovery(self):
        id = self.submit("/definitely-not-a-neko7-command")
        self.complete()
        self.assertEqual(self.phase(id)["state"], "failed")
        self.assertIsNone(self.phase(id)["exitCode"])
        self.assertTrue(self.call("logs", id, "--stream", "stderr").stdout)
        caps = json.loads(self.call("capabilities").stdout)
        self.assertEqual(caps["execution"], "durable-noninteractive")
        self.assertIn("bun", caps["runtimes"])


if __name__ == "__main__":
    unittest.main()
