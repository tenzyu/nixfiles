import json
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from plan import DocsScope, FleetScope, HostScope, parse_manifest, plan, pr_scope


def check(tier, *paths, kvm=False, trust="public", caches=("numtide",)):
    return dict(tier=tier, paths=paths, kvm=kvm, trust=trust, caches=caches)


DISK = "modules/hosts/neko5/system/disk.nix"
PRESERVE = "modules/hosts/neko5/system/preservation.nix"
MANIFEST = {
    "scopes": {"neko5": ["docs", "desktop", "storage"], "neko7": ["docs", "proxy", "vm", "guest"]},
    "checks": {
        "docs": check("t0"),
        "behavior": check("t1", caches=["splitcast", "numtide"]),
        "desktop": check("t2"),
        "proxy": check("t2"),
        "storage": check("t2", DISK, PRESERVE, kvm=True),
        "vm": check("t2", kvm=True),
        "guest": check("t2", kvm=True),
        "private": check("t2", trust="private-relay"),
        "patched": check("t3", "public/", trust="private-relay"),
        "editor": check("t3", "modules/features/editor.nix"),
        "splitcast": check("t3", "modules/features/splitcast/", caches=["splitcast"]),
    },
    "fullPaths": ["flake.nix", "flake.lock"],
    "artifacts": {"runtime": dict(paths=["modules/workloads/", "modules/features/splitcast/"],
                                  caches=["numtide", "splitcast"])},
    "imagePaths": ["modules/workloads/"],
    "workloads": [dict(name="photo", image="image", guest="system", check="guest")],
}
ALL = {"editor", "splitcast", "runtime", "photo"}


def names(result):
    return {entry["name"] for entry in result["t3_matrix"]}


class Admission(unittest.TestCase):
    def selected(self, *paths, event="pull_request", full=False):
        return plan(MANIFEST, "a" * 40, event, paths, full)

    def test_docs(self):
        result = self.selected("docs/line\nbreak.md", "README.md", "AGENTS.md")
        self.assertEqual(result, dict(rev="a" * 40, t0_checks="docs", t1_checks="",
                                      t2_daemon_checks="", t2_vm_matrix=[], t3_matrix=[], caches="numtide"))

    def test_isolated_hosts(self):
        for host, daemon, vms in [("neko5", "desktop", []), ("neko7", "proxy", ["guest", "vm"])]:
            result = self.selected(f"modules/hosts/{host}/home/apps.nix")
            self.assertEqual(result["t0_checks"], "validation.tiers.t0-" + host)
            self.assertEqual(result["t1_checks"], "validation.tiers.t1-" + host)
            self.assertEqual(result["t2_daemon_checks"], daemon)
            self.assertEqual(result["t2_vm_matrix"], vms)
            self.assertEqual(result["caches"], "numtide")
        for path in (DISK, PRESERVE):
            self.assertEqual(self.selected(path)["t2_vm_matrix"], ["storage"])

    def test_public_fleet(self):
        for paths in [[], ["docs/guide.md", DISK], [DISK, "modules/hosts/neko7/foo"],
                      ["modules/hosts/neko5/meta.nix"], ["modules/hosts/neko7/meta.nix"],
                      ["modules/hosts/neko7/system/kernel-producer.nix"],
                      ["modules/hosts/neko7/system/nix-builder.nix"],
                      ["modules/hosts/neko50/home/apps.nix"], ["modules/checks/_framework/a.nix"]]:
            with self.subTest(paths=paths):
                result = self.selected(*paths)
                self.assertEqual(result["t0_checks"], "validation.tiers.t0")
                self.assertEqual(result["t1_checks"], "validation.tiers.t1")
                self.assertEqual(result["t2_daemon_checks"], "desktop proxy")
                self.assertEqual(result["t2_vm_matrix"], ["guest", "storage", "vm"])
                self.assertEqual(result["t3_matrix"], [])
                self.assertEqual(result["caches"], "numtide splitcast")

    def test_supply_chain_modes(self):
        for event in ["push", "pull_request", "workflow_dispatch"]:
            for path, expected in [("flake.lock", ALL), ("flake.nix", ALL),
                                   ("modules/features/editor.nix", {"editor"}),
                                   ("modules/features/editor.nix.bak", set()),
                                   ("modules/workloads/new.nix", {"runtime", "photo"}),
                                   ("modules/features/splitcast/source", {"runtime", "splitcast"})]:
                self.assertEqual(names(self.selected(path, event=event)), expected)
        self.assertEqual(names(self.selected(event="schedule")), ALL)
        self.assertEqual(names(self.selected(event="workflow_dispatch", full=True)), ALL)
        self.assertEqual(names(self.selected("README.md", full=True)), set())
        self.assertEqual(self.selected("README.md", event="push")["t0_checks"], "validation.tiers.t0")
        image = self.selected("modules/workloads/new.nix")["t3_matrix"][-1]
        self.assertEqual(image, dict(name="photo", kind="image", target="packages.x86_64-linux.image",
                                     caches="numtide", check="guest", guest="system", kvm=True))

    def test_new_package_from_manifest(self):
        new = {"package-foo": check("t3", "public/pkgs/foo/")}
        manifest = MANIFEST | {"checks": MANIFEST["checks"] | new}
        for event in ("pull_request", "push"):
            result = plan(manifest, "a" * 40, event, ["public/pkgs/foo/test.nix"])
            self.assertEqual(names(result), {"package-foo"})
            self.assertEqual(result["t3_matrix"][0]["target"], "checks.x86_64-linux.package-foo")
            self.assertFalse(names(plan(manifest, "a" * 40, event, ["public/pkgs/foobar/test.nix"])))

    def test_boundary_validation_and_scope_union(self):
        parsed = parse_manifest(MANIFEST)
        self.assertEqual(pr_scope(["README.md"], parsed.scopes), DocsScope())
        self.assertEqual(
            pr_scope(["modules/hosts/neko5/home/apps.nix"], parsed.scopes),
            HostScope(host="neko5", allowed_checks=parsed.scopes["neko5"]),
        )
        self.assertEqual(pr_scope(["modules/hosts/neko5/meta.nix"], parsed.scopes), FleetScope())
        bad_tier = MANIFEST | {"checks": MANIFEST["checks"] | {"bad": check("t9")}}
        with self.assertRaisesRegex(ValueError, "Invalid tier"):
            parse_manifest(bad_tier)
        bad_trust = MANIFEST | {"checks": MANIFEST["checks"] | {"bad": check("t1", trust="unknown")}}
        with self.assertRaisesRegex(ValueError, "Invalid trust"):
            parse_manifest(bad_trust)


class GitEvents(unittest.TestCase):
    def setUp(self):
        directory = tempfile.TemporaryDirectory()
        self.addCleanup(directory.cleanup)
        self.root = Path(directory.name)
        self.git("init", "-q", "-b", "main")
        self.before = self.commit("flake.nix")

    def git(self, *args):
        return subprocess.check_output(["git", "-c", "user.name=CI", "-c", "user.email=ci@example.invalid",
                                        "-c", "commit.gpgsign=false", *args], cwd=self.root, text=True).strip()

    def commit(self, path):
        file = self.root / path
        file.parent.mkdir(parents=True, exist_ok=True)
        file.touch()
        self.git("add", path)
        self.git("commit", "-qm", "test: change")
        return self.git("rev-parse", "HEAD")

    def selected(self, event="pull_request", before="", branch="main", rev=None):
        env = dict(os.environ, GITHUB_SHA=rev or self.git("rev-parse", "HEAD"), GITHUB_EVENT_NAME=event,
                   BEFORE_SHA=before, GITHUB_REF="refs/heads/" + branch, FULL_SUPPLY_CHAIN="false")
        output = subprocess.check_output([sys.executable, "-B", Path(__file__).with_name("plan.py").resolve()],
                                         cwd=self.root, text=True, env=env, input=json.dumps(MANIFEST),
                                         stderr=subprocess.PIPE)
        result = json.loads((self.root / "relay-plan.json").read_text())
        self.assertEqual(result["rev"], env["GITHUB_SHA"])
        fields = dict(line.split("=", 1) for line in output.splitlines())
        for key in ("t2_vm_matrix", "t3_matrix"):
            fields[key] = json.loads(fields[key])
        self.assertEqual(result, fields)
        return result

    def test_first_parent_and_rename(self):
        self.git("checkout", "-qb", "topic")
        self.commit("docs/line\nbreak.md")
        self.git("checkout", "-q", "main")
        self.commit("flake.lock")
        self.git("merge", "--no-ff", "topic", "-m", "test: merge")
        self.assertEqual(self.selected()["t0_checks"], "docs")
        self.git("mv", "flake.nix", "README.md")
        self.git("commit", "-qm", "test: rename")
        self.assertEqual(names(self.selected()), ALL)

    def test_push_range_and_unavailable_base(self):
        self.commit("modules/features/editor.nix")
        self.commit("README.md")
        for branch in ("main", "develop"):
            self.assertEqual(names(self.selected("push", self.before, branch)), {"editor"})
        for before in ("", "0" * 40, "b" * 40):
            self.assertEqual(names(self.selected("push", before)), ALL)
        with self.assertRaises(subprocess.CalledProcessError):
            self.selected("push", rev=self.before)


if __name__ == "__main__":
    unittest.main()
