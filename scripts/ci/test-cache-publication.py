"""Offline negative controls for the cache publication boundary."""
import importlib.util
import os
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("publication", sys.argv.pop(1))
pub = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pub)

ROOT = "/nix/store/" + "0" * 32 + "-fixture"
DEP = "/nix/store/" + "1" * 32 + "-dependency"
DRV = ROOT + ".drv"
MEMBER = {"path": ROOT, "drv": DRV}
CANDIDATE = {"root": MEMBER, "members": [MEMBER], "eligible": True}
CTX = {"GITHUB_REPOSITORY": "tenzyu/nixfiles", "GITHUB_REF": "refs/heads/main",
       "GITHUB_EVENT_NAME": "push", "GITHUB_SHA": "abc"}
KEY = "official-1:public"


def info(size=1, references=(), signatures=()):
    return {"narHash": "sha256-fixture", "narSize": size,
            "references": list(references), "signatures": list(signatures)}


class Admission(unittest.TestCase):
    def test_selection(self):
        self.assertEqual(pub.select_candidate(CANDIDATE, {DRV}, lambda _: True),
                         ((ROOT, {ROOT}), None))
        for candidate, dag, realised in [
            ({**CANDIDATE, "eligible": False}, {DRV}, True),
            (CANDIDATE, set(), True),
            (CANDIDATE, {DRV}, False),
        ]:
            with self.subTest(candidate=candidate, dag=dag, realised=realised):
                selection, reason = pub.select_candidate(candidate, dag, lambda _: realised)
                self.assertIsNone(selection)
                self.assertTrue(reason)

    def test_custom_member_not_in_dag(self):
        candidate = {**CANDIDATE, "members": [MEMBER, {"path": DEP, "drv": DEP + ".drv"}]}
        with self.assertRaises(pub.Rejected):
            pub.select_candidate(candidate, {DRV}, lambda _: True)

    def test_reject_derivations_and_non_store_paths(self):
        for path in ("/tmp/foo", ROOT + ".drv", ROOT + "/child", "untrusted"):
            with self.subTest(path=path), self.assertRaises(pub.Rejected):
                pub.store_path(path)

    def test_closure_requires_known_public_dependency(self):
        local = {ROOT: info(references=[DEP]), DEP: info()}
        with patch.object(pub, "path_info", side_effect=[local, {}]), \
             patch.object(pub, "verify_signatures") as verify:
            with self.assertRaises(pub.Rejected):
                pub.audit_closure(ROOT, {ROOT})
            verify.assert_not_called()
        remote = {DEP: info(signatures=["cache.nixos.org-1:fixture"])}
        with patch.object(pub, "path_info", side_effect=[local, remote]), \
             patch.object(pub, "verify_signatures") as verify:
            self.assertEqual(pub.audit_closure(ROOT, {ROOT}), local)
            verify.assert_called_once_with(pub.UPSTREAM, pub.UPSTREAM_KEY, [DEP])

    def test_incomplete_closure(self):
        with patch.object(pub, "path_info", return_value={ROOT: info(references=[DEP])}):
            with self.assertRaises(pub.Rejected):
                pub.audit_closure(ROOT, {ROOT})

    def test_identity_and_expected_signature(self):
        local = {ROOT: info()}
        signed = {ROOT: info(signatures=["official-1:sig"])}
        pub.verify_same(local, signed, KEY)
        for remote in ({}, {ROOT: info()}, {ROOT: info(size=2, signatures=["official-1:sig"])},
                       {ROOT: info(references=[DEP], signatures=["official-1:sig"])},
                       {ROOT: info(signatures=["wrong-1:sig"])}):
            with self.subTest(remote=remote), self.assertRaises(pub.Rejected):
                pub.verify_same(local, remote, KEY)

    def test_budget_counts_unique_closure_not_just_custom(self):
        with patch.object(pub, "MAX_NAR_BYTES", 5):
            self.assertEqual(pub.budget({ROOT: info(2), DEP: info(3)}, {ROOT}),
                             {"objects": 2, "narBytes": 5, "customObjects": 1, "customNarBytes": 2})
            with self.assertRaises(pub.Rejected):
                pub.budget({ROOT: info(2), DEP: info(4)}, {ROOT})

    def test_context_rejects_pr_develop_fork_and_wrong_commit(self):
        pub.check_context(CTX, "abc")
        pub.check_context({**CTX, "GITHUB_EVENT_NAME": "workflow_dispatch"}, "abc")
        for changed in ({"GITHUB_REF": "refs/pull/1/merge"},
                        {"GITHUB_EVENT_NAME": "pull_request"},
                        {"GITHUB_EVENT_NAME": "pull_request_target"},
                        {"GITHUB_REF": "refs/heads/develop"},
                        {"GITHUB_REPOSITORY": "fork/nixfiles"},
                        {"GITHUB_SHA": "wrong"}):
            with self.subTest(changed=changed), self.assertRaises(pub.Rejected):
                pub.check_context({**CTX, **changed}, "abc")

    def test_prepare_receipt_records_current_revision_and_members(self):
        source = {"repository": "mahkoh/jay", "rev": "v2",
                  "license": ["GPL-3.0-only"],
                  "url": "https://github.com/mahkoh/jay/archive/v2.tar.gz"}
        data = {"validationOutput": DEP, "validationDrv": DEP + ".drv",
                "roots": {"jay": {**CANDIDATE, "source": source}}}
        with patch.object(pub, "registry", return_value=data), \
             patch.object(pub, "valid", return_value=True), \
             patch.object(pub, "run", return_value=DRV) as run, \
             patch.object(pub, "source_commit", return_value="new-commit"), \
             patch.object(pub, "audit_closure", return_value={ROOT: info()}):
            plan = pub.prepare(DEP)
            self.assertEqual(plan["commit"], "new-commit")
            self.assertEqual(plan["sources"]["jay"],
                             {"output": ROOT, "members": [ROOT], **source})
            run.assert_called_once_with("nix-store", "-qR", DEP + ".drv", timeout=300)

    def test_no_publish_on_denied_context(self):
        with patch.dict(os.environ, {**CTX, "GITHUB_EVENT_NAME": "pull_request",
                                    "CACHIX_AUTH_TOKEN": "fixture"}, clear=True), \
             patch.object(pub, "source_commit", return_value="abc"), \
             patch.object(pub, "prepare") as prepare, patch.object(pub.subprocess, "run") as run:
            with self.assertRaises(pub.Rejected):
                pub.publish(Path("unused"), ROOT, "unused")
            prepare.assert_not_called()
            run.assert_not_called()

    def test_token_only_reaches_cachix_after_admission(self):
        plan = {"commit": "abc", "validation": ROOT, "roots": [ROOT],
                "custom": [ROOT], "closure": {ROOT: info()}, "excluded": {},
                "metrics": pub.budget({ROOT: info()}, {ROOT})}
        def prepare(_):
            self.assertNotIn("CACHIX_AUTH_TOKEN", os.environ)
            return plan
        with tempfile.TemporaryDirectory() as work, \
             patch.dict(os.environ, {**CTX, "CACHIX_AUTH_TOKEN": "fixture"}, clear=True), \
             patch.object(pub, "source_commit", return_value="abc"), \
             patch.object(pub, "prepare", side_effect=prepare), \
             patch.object(pub, "cache_policy", return_value={}), \
             patch.object(pub, "check_public_identity"), patch.object(pub, "run") as verify, \
             patch.object(pub.subprocess, "run") as run:
            target = Path(work) / "plan.json"
            pub.publish(target, ROOT, "client")
            verify.assert_called_once_with("nix", "store", "verify", "--option", "require-sigs", "true", ROOT)
            args, kwargs = run.call_args
            self.assertEqual(args[0], ["client", "push", "--omit-deriver", pub.CACHE_NAME, ROOT])
            self.assertEqual(kwargs["env"]["CACHIX_AUTH_TOKEN"], "fixture")
            self.assertTrue(target.is_file())


if __name__ == "__main__":
    unittest.main()
