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
        self.git("commit", "--allow-empty", "-qm", "test: " + message)

    def selected(self, event="pull_request", cwd=None, *, repo="tenzyu/nixfiles", branch="topic"):
        output = subprocess.check_output(
            [sys.executable, Path(__file__).with_name("plan.py").resolve(), event],
            cwd=cwd or self.root, text=True,
            env={**os.environ, "GITHUB_REPOSITORY": repo, "GITHUB_REF": "refs/heads/" + branch})
        fields = dict(line.split("=", 1) for line in output.splitlines())
        return set(fields["checks"].split()), fields["integrations"], fields["hosts"]

    def test_pull_request(self):
        framework = {"framework", "composition-diagnostics", "formatting", "docs"}
        full = ({"validation"}, "true", "neko5 neko7")
        for files, expected in [
            (["docs/line\nbreak.md"], ({"docs"}, "false", "")),
            (["modules/checks/_framework/users.nix"], (framework, "false", "")),
            (["README.md", "modules/checks/_framework/users.nix"], full),
            (["modules/hosts/neko5/home/apps.nix", "modules/hosts/neko5/system/boot.nix"],
             ({"validation.neko5"}, "false", "neko5")),
            (["modules/hosts/neko5/system/disk.nix"], ({"validation.neko5"}, "true", "neko5")),
            (["modules/hosts/neko5/system/preservation.nix", "modules/hosts/neko5/home/apps.nix"],
             ({"validation.neko5"}, "true", "neko5")),
            (["modules/hosts/neko7/system/apps.nix"], ({"validation.neko7"}, "false", "neko7")),
            (["modules/hosts/neko5/meta.nix"], full),
            (["modules/hosts/neko7/meta.nix"], full),
            (["modules/hosts/neko7/system/kernel-producer.nix"], full),
            (["modules/hosts/neko7/system/nix-builder.nix", "modules/hosts/neko7/home/user.nix"], full),
            (["modules/hosts/neko7/system/a.nix", "modules/hosts/neko5/system/a.nix"], full),
            (["modules/hosts/neko7/system/b.nix", "docs/guide.md"], full),
            (["modules/hosts/neko5/system/b.nix", "modules/ops/kernel/test.nix"], full),
            (["modules/hosts/neko50/system/boot.nix"], full),
            (["modules/framework/default.nix"], full),
            (["modules/features/catppuccin/_catppuccin/source.json"], full),
            (["public/pkgs/operator-rom/host-telemetry.patch"], full),
            (["modules/features/game-servers/_commands/minecraft-backup/tests/fixture.nix"],
             full),
            (["flake.lock"], full),
            (["new/domain.md"], full),
            ([], full),
        ]:
            with self.subTest(files=files):
                for filename in files:
                    path = self.root / filename
                    path.parent.mkdir(parents=True, exist_ok=True)
                    path.write_text(str(files))
                self.commit("change")
                self.assertEqual(self.selected(), expected)

    def test_only_production_main_push_has_a_separate_patched_job(self):
        self.assertEqual(self.selected("push", branch="main"), ({"validation.standard"}, "true", "neko5 neko7"))
        for event, repo, branch in [
            ("push", "fork/nixfiles", "main"),
            ("push", "tenzyu/nixfiles", "develop"),
            ("workflow_dispatch", "tenzyu/nixfiles", "main"),
        ]:
            with self.subTest(event=event, repo=repo, branch=branch):
                self.assertEqual(self.selected(event, repo=repo, branch=branch), ({"validation"}, "true", "neko5 neko7"))

    def test_move_into_docs_keeps_source_checks(self):
        self.git("mv", "flake.nix", "README.md")
        self.commit("rename")
        self.assertEqual(self.selected(), ({"validation"}, "true", "neko5 neko7"))

    def test_shallow_merge_uses_first_parent_only_for_pull_requests(self):
        self.git("checkout", "-qb", "topic")
        (self.root / "README.md").touch()
        self.commit("guide")
        self.git("checkout", "-q", "main")
        (self.root / "flake.nix").write_text("changed on main")
        self.commit("main")
        self.git("merge", "--no-ff", "topic", "-m", "test: merge topic")
        with tempfile.TemporaryDirectory() as checkout:
            self.git("clone", "-q", "--depth=2", self.root.as_uri(), checkout)
            self.assertEqual(self.selected(cwd=checkout), ({"docs"}, "false", ""))
            for event in ("push", "workflow_dispatch"):
                self.assertEqual(self.selected(event, checkout), ({"validation"}, "true", "neko5 neko7"))


if __name__ == "__main__":
    unittest.main()
