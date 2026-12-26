import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path


class Admission(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.git("init", "-q", "-b", "main")
        (self.root / "flake.nix").write_text("base")
        self.commit("base")

    def git(self, *args):
        subprocess.run(["git", "-c", "user.name=CI", "-c", "user.email=ci@example.invalid",
                        "-c", "commit.gpgsign=false", *args], cwd=self.root, check=True,
                       stdout=subprocess.DEVNULL)

    def commit(self, message):
        self.git("add", ".")
        self.git("commit", "--allow-empty", "-qm", message)

    def selected(self, event="pull_request", cwd=None, *, repo="tenzyu/nixfiles", branch="topic"):
        output = subprocess.check_output(
            [sys.executable, Path(__file__).with_name("plan.py").resolve(), event],
            cwd=cwd or self.root, text=True,
            env={**os.environ, "GITHUB_REPOSITORY": repo, "GITHUB_REF": "refs/heads/" + branch})
        fields = dict(line.split("=", 1) for line in output.splitlines())
        return set(fields["checks"].split()), fields["mcp"], fields["compute"]

    def test_pull_request(self):
        framework = {"framework", "composition-diagnostics", "formatting", "docs"}
        for files, expected in [
            (["docs/line\nbreak.md"], ({"docs"}, "false", "false")),
            (["README.md", "tests/framework/users.nix"], (framework, "false", "false")),
            (["tests/framework/test-composition-diagnostics.sh"], (framework, "false", "false")),
            (["tests/framework/fixtures/composition-diagnostics.nix"], (framework, "false", "false")),
            (["modules/features/gaming/steam.nix"], ({"validation"}, "false", "false")),
            (["modules/features/development/herdr/integrations/jay.nix"], ({"validation"}, "false", "false")),
            (["modules/features/desktop/jay/integrations/cclip.nix"], ({"validation"}, "false", "false")),
            (["modules/features/development/_neko7-mcp/neko7-mcp-http.mjs"], ({"validation"}, "true", "false")),
            (["scripts/test-measure-neko7-mcp.py"], ({"validation"}, "true", "false")),
            (["modules/workloads/immich.nix"], ({"validation"}, "false", "true")),
            (["modules/checks/compute-host.nix"], ({"validation"}, "false", "true")),
            (["modules/workloads/immich.nix", "modules/features/development/neko7-mcp.nix"],
             ({"validation"}, "true", "true")),
            (["flake.lock"], ({"validation"}, "true", "true")),
            (["new/domain.md"], ({"validation"}, "true", "true")),
            ([], ({"validation"}, "true", "true")),
        ]:
            with self.subTest(files=files):
                for filename in files:
                    path = self.root / filename
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_text(str(files))
                self.commit("change")
                self.assertEqual(self.selected(), expected)

    def test_only_production_main_push_has_a_separate_patched_job(self):
        self.assertEqual(self.selected("push", branch="main"), ({"validation.standard"}, "true", "true"))
        for event, repo, branch in [
            ("push", "fork/nixfiles", "main"),
            ("push", "tenzyu/nixfiles", "develop"),
            ("workflow_dispatch", "tenzyu/nixfiles", "main"),
        ]:
            with self.subTest(event=event, repo=repo, branch=branch):
                self.assertEqual(self.selected(event, repo=repo, branch=branch), ({"validation"}, "true", "true"))

    def test_move_into_docs_keeps_source_checks(self):
        self.git("mv", "flake.nix", "README.md")
        self.commit("rename")
        self.assertEqual(self.selected(), ({"validation"}, "true", "true"))

    def test_shallow_merge_uses_first_parent_only_for_pull_requests(self):
        self.git("checkout", "-qb", "topic")
        (self.root / "README.md").touch()
        self.commit("guide")
        self.git("checkout", "-q", "main")
        (self.root / "flake.nix").write_text("changed on main")
        self.commit("main")
        self.git("merge", "--no-ff", "topic", "-m", "merge")
        with tempfile.TemporaryDirectory() as checkout:
            self.git("clone", "-q", "--depth=2", self.root.as_uri(), checkout)
            self.assertEqual(self.selected(cwd=checkout), ({"docs"}, "false", "false"))
            for event in ("push", "workflow_dispatch"):
                self.assertEqual(self.selected(event, checkout), ({"validation"}, "true", "true"))


if __name__ == "__main__":
    unittest.main()
