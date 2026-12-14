import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import time
import unittest

POLICY = Path(sys.argv.pop()).resolve()
CLI = Path(sys.argv.pop()).resolve()
CLI_ARGS = [sys.executable, str(CLI), str(POLICY)]
WORKERS = json.loads(POLICY.read_text())
EXEC_PROFILES = {w["profile"]: w for w in WORKERS if w["profile"] is not None}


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
            [*CLI_ARGS, *args], cwd=self.home, env=self.env,
            capture_output=True, text=True, check=check,
        )

    def complete(self):
        self.call("worker")
        self.call("recover")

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
            [*CLI_ARGS, "worker"], cwd=self.home, env=self.env,
            stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL,
        )

    def test_success_failure_and_queue(self):
        good = self.submit()
        bad = self.submit(".#fail")
        self.assertEqual(self.phase(good)["state"], "queued")
        self.complete()
        self.assertEqual(self.phase(good)["state"], "succeeded")
        self.assertEqual(self.phase(bad)["state"], "queued")
        self.complete()
        self.assertEqual(self.phase(bad)["state"], "failed")
        self.assertEqual(self.phase(bad)["exitCode"], 7)
        argv = json.loads(self.call("logs", good).stdout)
        self.assertIn(["sandbox", "true"], [argv[i:i+2] for i in range(len(argv))])
        self.assertIn(["sandbox-fallback", "false"], [argv[i:i+2] for i in range(len(argv))])

    def test_cancel_queued(self):
        id = self.submit()
        self.call("cancel", id)
        self.complete()
        self.assertEqual(self.phase(id)["state"], "cancelled")

    def test_cancel_running(self):
        id = self.submit(".#hold")
        worker = self.worker()
        try:
            self.wait_running(id)
            self.call("cancel", id)
            self.assertEqual(worker.wait(timeout=15), 0)
            self.assertEqual(self.phase(id)["state"], "finishing")
            self.call("recover")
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
        self.complete()
        self.assertEqual(self.phase(id)["state"], "succeeded")

    def test_idempotent_submit_and_repair(self):
        id = "a" * 32
        cmd = ("submit", "--id", id, ".#default")
        self.assertEqual(self.call(*cmd).stdout.strip(), id)
        (self.root / "pending" / id).unlink()
        self.assertEqual(self.phase(id)["state"], "unpublished")
        self.assertEqual(self.call(*cmd).stdout.strip(), id)
        self.complete()
        self.assertEqual(self.phase(id)["state"], "succeeded")
        self.assertEqual(self.call(*cmd).stdout.strip(), id)
        self.complete()
        self.assertEqual(len(self.call("logs", id).stdout.splitlines()), 1)
        self.assertNotEqual(self.call("submit", "--id", id, ".#fail", check=False).returncode, 0)

    def test_persisted_request_rejects_mixed_modes(self):
        id = self.submit()
        request = self.root / "jobs" / id / "request.json"
        record = json.loads(request.read_text())
        record["argv"] = ["true"]
        request.write_text(json.dumps(record))
        self.complete()
        self.assertEqual(self.phase(id)["state"], "failed")
        self.assertEqual(self.phase(id)["exitCode"], 1)
        self.assertIn("expected one Nix installable", self.call("logs", id).stdout)

    def test_invalid_request(self):
        self.assertNotEqual(self.call("submit", "--", "--option", check=False).returncode, 0)
        self.assertNotEqual(self.call("status", "../outside", check=False).returncode, 0)
        outside = subprocess.run(
            [*CLI_ARGS, "submit", ".#default"], cwd=self.home.parent,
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
            [*CLI_ARGS, "--exec", "worker"], cwd=self.home,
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


class BatchAndProfiles(unittest.TestCase):
    def setUp(self):
        self.tmp = tempfile.TemporaryDirectory()
        self.addCleanup(self.tmp.cleanup)
        self.home = Path(self.tmp.name)
        self.env = dict(os.environ, HOME=str(self.home))
        self.state = self.home / ".local/state"
        bin = self.home / "bin"
        bin.mkdir()
        nix = bin / "nix"
        nix.write_text("#!" + sys.executable + "\nimport sys, time\n"
                       "print('started', flush=True)\n"
                       "if sys.argv[-1] == '.#hold': time.sleep(120)\n"
                       "sys.exit(7 if sys.argv[-1] == '.#bad' else 0)\n")
        nix.chmod(0o700)
        self.env["PATH"] = str(bin) + os.pathsep + os.environ["PATH"]

    def argv(self, profile, *args):
        prefix = [] if profile == "build" else ["--exec", "--profile", profile]
        return [*CLI_ARGS, *prefix, *args]

    def call(self, profile, *args, check=True):
        return subprocess.run(self.argv(profile, *args), cwd=self.home, env=self.env,
                              capture_output=True, text=True, check=check)

    def phase(self, profile, id):
        return json.loads(self.call(profile, "status", id).stdout)["state"]

    def complete(self, profile):
        self.call(profile, "worker")
        self.call(profile, "recover")

    def worker(self, profile):
        proc = subprocess.Popen(self.argv(profile, "worker"), cwd=self.home, env=self.env,
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        def cleanup():
            if proc.poll() is None:
                proc.kill()
                proc.wait()
        self.addCleanup(cleanup)
        return proc

    def wait_for(self, profile, id, state):
        deadline = time.monotonic() + 10
        while time.monotonic() < deadline:
            if self.phase(profile, id) == state:
                return
            time.sleep(.05)
        self.fail(f"{profile} {id} did not reach {state}")

    def test_batch_manifest_idempotency_partial_publication_and_mixed_results(self):
        batch_id = "a" * 32
        args = ("submit-batch", "--id", batch_id, ".#good", ".#bad")
        first = json.loads(self.call("build", *args).stdout)
        good, bad = first["jobs"]
        self.assertNotEqual(good, bad)
        root = self.state / "neko7-build"
        # Simulate a process interrupted after manifest publication but
        # before all child requests have been written.
        import shutil
        (root / "pending" / bad).unlink()
        shutil.rmtree(root / "jobs" / bad)
        status = json.loads(self.call("build", "batch-status", batch_id).stdout)
        self.assertEqual([j["state"] for j in status["jobs"]], ["queued", "unpublished"])
        self.assertEqual(json.loads(self.call("build", *args).stdout), first)
        self.assertNotEqual(self.call("build", "submit-batch", "--id", batch_id,
                                      ".#different", check=False).returncode, 0)
        self.complete("build")
        self.complete("build")
        states = json.loads(self.call("build", "batch-status", batch_id).stdout)["jobs"]
        self.assertEqual([(j["state"], j["exitCode"]) for j in states],
                         [("succeeded", 0), ("failed", 7)])
        self.assertEqual(json.loads(self.call("build", *args).stdout), first)
        statuses = json.loads(self.call("build", "status", good, "f"*32, bad).stdout)
        self.assertEqual([j["state"] for j in statuses], ["succeeded", "unknown", "failed"])

    def test_invalid_batch_is_not_partially_enqueued(self):
        self.assertNotEqual(self.call("build", "submit-batch", "--id", "a"*32,
                                      ".#valid", "--", "--option", check=False).returncode, 0)
        self.assertEqual(list((self.state / "neko7-build/pending").iterdir()), [])
        self.assertNotEqual(self.call("build", "submit-batch", "--id", "b"*32,
                                      *[".#good"]*65, check=False).returncode, 0)

    def test_profile_separate_queue_and_capability_discovery(self):
        id = "a"*32
        for profile in EXEC_PROFILES:
            self.call(profile, "submit", "--id", id, "--", sys.executable, "-c",
                      "import os; print(sorted(os.sched_getaffinity(0)))")
            self.assertEqual(self.phase(profile, id), "queued")
        self.complete("benchmark")
        affinity = json.loads((self.state / "neko7-exec-benchmark/jobs" / id / "affinity.json").read_text())
        self.assertEqual(json.loads(self.call("benchmark", "logs", id).stdout), [affinity["cpu"]])
        self.assertEqual(self.phase("default", id), "queued")
        self.assertEqual(self.phase("loopback", id), "queued")
        caps = json.loads(self.call("default", "capabilities").stdout)
        self.assertTrue({"default", "loopback", "benchmark"} <= set(caps["profiles"]))
        self.assertEqual(set(caps["profiles"]), set(EXEC_PROFILES))
        for profile, worker in EXEC_PROFILES.items():
            self.assertTrue((self.state / worker["queue"] / "jobs" / id).is_dir())
        self.assertEqual(set(caps["profiles"]["benchmark"]["excludes"]),
                         {w["queue"] for w in WORKERS if w["profile"] != "benchmark"})
        self.assertIn("neko7-build", caps["profiles"]["benchmark"]["excludes"])
        self.assertNotEqual(self.call("../bad", "capabilities", check=False).returncode, 0)

    def test_benchmark_waits_through_build_cleanup_and_blocks_new_build(self):
        build = self.call("build", "submit", ".#hold").stdout.strip()
        worker = self.worker("build")
        self.wait_for("build", build, "running")
        bench = self.call("benchmark", "submit", "--", sys.executable, "-c",
                          "print('benchmark')").stdout.strip()
        bw = self.worker("benchmark")
        time.sleep(.4)
        self.assertEqual(self.phase("benchmark", bench), "queued")
        self.call("build", "cancel", build)
        self.assertEqual(worker.wait(timeout=15), 0)
        self.assertEqual(self.phase("build", build), "finishing")
        time.sleep(.4)
        self.assertEqual(self.phase("benchmark", bench), "queued")
        self.call("build", "recover")
        self.assertEqual(bw.wait(timeout=10), 0)
        self.assertEqual(self.phase("benchmark", bench), "finishing")
        follow = self.call("build", "submit", ".#good").stdout.strip()
        fw = self.worker("build")
        time.sleep(.4)
        self.assertEqual(self.phase("build", follow), "queued")
        self.call("benchmark", "recover")
        self.assertEqual(fw.wait(timeout=10), 0)
        self.call("build", "recover")
        self.assertEqual(self.phase("build", follow), "succeeded")

    def test_all_shared_profiles_exclude_benchmark_through_cleanup(self):
        # This exercises any newly declared shared profile without adding
        # a test registration. Every ordinary queue keeps its active
        # marker until cleanup, even though the command already exited.
        shared = [w["profile"] or "build" for w in WORKERS
                  if not w["exclusiveSingleCpu"]]
        for profile in shared:
            args = (".#good",) if profile == "build" else ("--", sys.executable, "-c", "pass")
            job = self.call(profile, "submit", *args).stdout.strip()
            self.call(profile, "worker")
            self.assertEqual(self.phase(profile, job), "finishing")
        bench = self.call("benchmark", "submit", "--", sys.executable, "-c", "pass").stdout.strip()
        bw = self.worker("benchmark")
        for profile in shared:
            time.sleep(.3)
            self.assertEqual(self.phase("benchmark", bench), "queued")
            self.call(profile, "recover")
        self.assertEqual(bw.wait(timeout=10), 0)
        self.assertEqual(self.phase("benchmark", bench), "finishing")
        # The reverse edge excludes every shared worker until recovery.
        waiting = []
        for profile in shared:
            args = (".#good",) if profile == "build" else ("--", sys.executable, "-c", "pass")
            job = self.call(profile, "submit", *args).stdout.strip()
            waiting.append((profile, job, self.worker(profile)))
        time.sleep(.4)
        for profile, job, _ in waiting:
            self.assertEqual(self.phase(profile, job), "queued")
        self.call("benchmark", "recover")
        for profile, job, proc in waiting:
            self.assertEqual(proc.wait(timeout=10), 0)
            self.call(profile, "recover")
            self.assertEqual(self.phase(profile, job), "succeeded")

    def test_waiting_profile_can_be_cancelled_without_spawn(self):
        bench = self.call("benchmark", "submit", "--", sys.executable, "-c", "pass").stdout.strip()
        self.call("benchmark", "worker")  # hold finishing marker
        id = self.call("loopback", "submit", "--", sys.executable, "-c", "raise AssertionError").stdout.strip()
        worker = self.worker("loopback")
        time.sleep(.3)
        self.call("loopback", "cancel", id)
        self.assertEqual(worker.wait(timeout=10), 0)
        self.assertEqual(self.phase("loopback", id), "cancelled")
        self.call("benchmark", "recover")
        self.assertEqual(self.phase("benchmark", bench), "succeeded")


if __name__ == "__main__":
    unittest.main()
