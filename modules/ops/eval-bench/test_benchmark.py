import importlib.util
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch


spec = importlib.util.spec_from_file_location("benchmark", sys.argv.pop(1))
bench = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bench)


class BenchmarkTest(unittest.TestCase):
    def test_measurement_uses_fresh_process_and_reports_stats(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            fake = root / "nix"
            fake.write_text(
                f"#!{sys.executable}\n"
                "import json, os, sys\n"
                "assert os.environ['NIX_SHOW_STATS'] == '1'\n"
                "args = sys.argv[1:]\n"
                "assert args[args.index('allow-import-from-derivation') + 1] == 'false'\n"
                "with open(os.environ['NIX_SHOW_STATS_PATH'], 'w') as stats:\n"
                "    json.dump({'gc': {'cycles': 1}}, stats)\n"
                "print(json.dumps({'neko7': args[args.index('eval-cache') + 1]}))\n"
            )
            fake.chmod(0o755)
            with patch.dict(bench.os.environ, {"PATH": directory}):
                cold = bench.evaluate(root, "sha", "neko7", "cold")
                warm = bench.evaluate(root, "sha", "neko7", "warm")
        self.assertEqual(cold["drvPaths"], {"neko7": "false"})
        self.assertEqual(warm["drvPaths"], {"neko7": "true"})
        self.assertEqual(cold["revision"], "sha")
        self.assertEqual(cold["nixStats"], {"gc": {"cycles": 1}})
        self.assertGreater(cold["peakRssKiB"], 0)
        self.assertGreaterEqual(cold["elapsedMs"], 0)

    def test_compare_checks_every_host_output(self):
        before = {path: "old" for paths in bench.HOST_PATHS.values() for path in paths}
        after = {**before, "neko5": "new", "neko5-recovery": "new"}
        diff = bench.compare(before, after, ["neko5"])
        self.assertTrue(diff["matchesExpected"])
        self.assertEqual(set(diff["changedDrvPaths"]), {"neko5", "neko5-recovery"})
        diff = bench.compare(before, {**after, "neko7": "new"}, ["neko5"])
        self.assertFalse(diff["matchesExpected"])
        self.assertEqual(diff["changedHosts"], ["neko5", "neko7"])
        self.assertFalse(bench.compare(before, before, ["neko5"])["matchesExpected"])

    def test_failed_evaluation_records_exit_and_keeps_other_samples(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            fake = root / "nix"
            fake.write_text(
                f"#!{sys.executable}\n"
                "import sys\n"
                "if any('.validation.' in arg for arg in sys.argv):\n"
                "    sys.exit(7)\n"
                "print('{\"neko7\": \"drv\"}')\n"
            )
            fake.chmod(0o755)
            with patch.dict(bench.os.environ, {"PATH": directory}):
                records = bench.collect(root, "sha", ["validation", "neko7"], False)
        self.assertEqual([row.get("exitCode") for row in records], [7, 7, None, None])
        self.assertEqual(records[0]["drvPaths"], {})
        self.assertIsNone(records[0]["nixStats"])
        self.assertEqual(records[-1]["drvPaths"], {"neko7": "drv"})
        self.assertIn("exit 7", bench.table(records))

    def test_failed_mutation_restores_checkout_and_removes_worktree(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            bench.git(root, "init", "--quiet")
            original = "{\n  system.stateVersion = \"26.11\";\n}\n"
            (root / "host.nix").write_text(original)
            bench.git(root, "add", "host.nix")
            bench.git(root, "-c", "user.name=Test", "-c", "user.email=test@example.invalid",
                      "-c", "core.hooksPath=/dev/null", "commit", "--quiet", "-m", "test")
            revision = bench.git(root, "rev-parse", "HEAD")
            with self.assertRaisesRegex(RuntimeError, "interrupted"):
                with bench.worktree(root, revision) as checkout:
                    with bench.mutation(checkout, "host.nix", "  system.stateVersion"):
                        self.assertIn("NIXFILES_EVAL_BENCH", (checkout / "host.nix").read_text())
                        self.assertEqual((root / "host.nix").read_text(), original)
                        raise RuntimeError("interrupted")
            self.assertFalse(checkout.exists())
            self.assertEqual(bench.git(root, "status", "--porcelain"), "")


if __name__ == "__main__":
    unittest.main()
