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
GATE = {"path": "/nix/store/" + "2" * 32 + "-gate",
        "drv": "/nix/store/" + "2" * 32 + "-gate.drv"}
POLICY_GATE = {"path": "/nix/store/" + "3" * 32 + "-policy",
               "drv": "/nix/store/" + "3" * 32 + "-policy.drv"}
VALIDATION_DRV = "/nix/store/" + "4" * 32 + "-validation.drv"
CANDIDATE = {"root": MEMBER, "members": [MEMBER], "gate": GATE, "eligible": True}
DAG = {DRV, GATE["drv"], POLICY_GATE["drv"], VALIDATION_DRV}
CTX = {"GITHUB_REPOSITORY": "tenzyu/nixfiles", "GITHUB_REF": "refs/heads/main",
       "GITHUB_EVENT_NAME": "push", "GITHUB_SHA": "abc"}
KEY = "official-1:public"


def info(size=1, references=(), signatures=()):
    return {"narHash": "sha256-fixture", "narSize": size,
            "references": list(references), "signatures": list(signatures)}


class Admission(unittest.TestCase):
    def test_producer_waits_only_for_requested_outputs(self):
        key = "neko7-cache-1:" + "A" * 43 + "="
        env = {**CTX, "NEKO7_CACHE_KEY": key}
        metadata = dict(drvPath=DRV, out=ROOT, modules=DEP, seed=GATE["path"])
        with patch.dict(os.environ, env, clear=True), \
             patch.object(pub, "source_commit", return_value="abc"), \
             patch.object(pub, "selected_kernel", return_value=metadata), \
             patch.object(pub, "run", return_value="100.70.80.90") as lookup, \
             patch.object(pub, "path_info", side_effect=[subprocess.CalledProcessError(1, "nix"), {}, {}]), \
             patch.object(pub.time, "sleep") as sleep, \
             patch.object(pub, "receive_outputs") as copy:
            pub.receive_kernel()
            sleep.assert_called_once_with(60)
            copy.assert_called_once_with([ROOT, DEP], "http://100.70.80.90:5000", key)
            pub.receive_kernel(seed=True)
            copy.assert_called_with([GATE["path"]], "http://100.70.80.90:5000", key)
            lookup.return_value = "203.0.113.1"
            with self.assertRaises(pub.Rejected):
                pub.receive_kernel()
            os.environ["NEKO7_CACHE_KEY"] = "invalid"
            with self.assertRaises(pub.Rejected):
                pub.receive_kernel()
            os.environ["GITHUB_REF"] = "refs/heads/topic"
            with self.assertRaisesRegex(pub.Rejected, "trusted main"):
                pub.receive_kernel()
            self.assertEqual(copy.call_count, 2)

    def test_kernel_requires_both_outputs_and_generated_pds_config(self):
        with tempfile.TemporaryDirectory() as work, patch.object(pub, "valid", return_value=True) as valid:
            config = Path(work) / "config"
            kernel = dict(isZen=True, license="GPL-2.0-only", config=config, out=ROOT, modules=DEP)
            config.write_text("CONFIG_SCHED_ALT=y\nCONFIG_SCHED_PDS=y\n")
            with self.assertRaises(pub.Rejected):
                pub.kernel_roots(kernel)
            config.write_text(config.read_text() + "CONFIG_SCHED_PDS_SLEEP_CREDIT=y\n")
            self.assertEqual(pub.kernel_roots(kernel), [ROOT, DEP])
            for change in (dict(isZen=False), dict(license="unknown"), dict(modules=ROOT)):
                with self.assertRaises(pub.Rejected):
                    pub.kernel_roots(kernel | change)
            valid.side_effect = lambda path: path != DEP
            with self.assertRaises(pub.Rejected):
                pub.kernel_roots(kernel)

    def test_seed_accepts_only_ccache_objects(self):
        with tempfile.TemporaryDirectory() as directory:
            root = Path(directory)
            with self.assertRaises(pub.Rejected):
                pub.check_seed(root)
            (root / "ab").mkdir()
            (root / "ab" / ("1" * 38)).write_bytes(b"object")
            with self.assertRaises(pub.Rejected):
                pub.check_seed(root)
            (root / "ab" / ("1" * 38)).write_bytes(b"zKwBAAEBAQAAAABrImT8BjQuMTQu")
            pub.check_seed(root)
            entry = root / "ab" / ("1" * 38)
            entry.write_bytes(b"\xffbad")
            with self.assertRaises(pub.Rejected):
                pub.check_seed(root)
            entry.write_bytes(b"\xff\xcc\xac" + bytes(32))
            pub.check_seed(root)
            (root / "ab" / ("2" * 38)).symlink_to("/dev/null")
            with self.assertRaises(pub.Rejected):
                pub.check_seed(root)

    def test_kernel_audits_joint_closure(self):
        local = {ROOT: info(), DEP: info(references=[ROOT])}
        with patch.object(pub, "path_info", side_effect=[local, {}]) as query:
            self.assertEqual(pub.audit_closure([ROOT, DEP], {ROOT, DEP}), local)
            self.assertEqual(query.call_args_list[0].args, ([ROOT, DEP],))

    def test_selection(self):
        with patch.object(pub, "derivation_requisites", return_value={DRV}):
            self.assertEqual(pub.select_candidate(CANDIDATE, DAG, lambda _: True),
                             ((ROOT, {ROOT}), None))
            for candidate, dag, realised in [
                ({**CANDIDATE, "eligible": False}, DAG, {ROOT, GATE["path"]}),
                (CANDIDATE, DAG - {DRV}, {ROOT, GATE["path"]}),
                (CANDIDATE, DAG - {GATE["drv"]}, {ROOT, GATE["path"]}),
                (CANDIDATE, DAG, {ROOT}),
                (CANDIDATE, DAG, {GATE["path"]}),
            ]:
                with self.subTest(candidate=candidate, dag=dag, realised=realised):
                    selection, reason = pub.select_candidate(candidate, dag, realised.__contains__)
                    self.assertIsNone(selection)
                    self.assertTrue(reason)

    def test_custom_member_not_in_package_gate_dag(self):
        candidate = {**CANDIDATE, "members": [MEMBER, {"path": DEP, "drv": DEP + ".drv"}]}
        with patch.object(pub, "derivation_requisites", return_value={DRV}):
            with self.assertRaises(pub.Rejected):
                pub.select_candidate(candidate, DAG | {DEP + ".drv"}, lambda _: True)

    def test_wrong_gate_cannot_authorise_package(self):
        with patch.object(pub, "derivation_requisites", return_value={DEP + ".drv"}):
            with self.assertRaises(pub.Rejected):
                pub.select_candidate(CANDIDATE, DAG, lambda _: True)
        with patch.object(pub, "derivation_requisites", return_value={DRV}):
            with self.assertRaises(pub.Rejected):
                pub.select_candidate({**CANDIDATE, "gate": MEMBER}, DAG, lambda _: True)

    def test_reject_derivations_and_non_store_paths(self):
        for path in ("/tmp/foo", ROOT + ".drv", ROOT + "/child", "untrusted"):
            with self.subTest(path=path), self.assertRaises(pub.Rejected):
                pub.store_path(path)

    def test_closure_requires_known_public_dependency(self):
        local = {ROOT: info(references=[DEP]), DEP: info()}
        with patch.object(pub, "path_info", side_effect=[local, {}]), \
             patch.object(pub, "verify_signatures") as verify:
            with self.assertRaises(pub.Rejected):
                pub.audit_closure([ROOT], {ROOT})
            verify.assert_not_called()
        remote = {DEP: info(signatures=["cache.nixos.org-1:fixture"])}
        with patch.object(pub, "path_info", side_effect=[local, remote]), \
             patch.object(pub, "verify_signatures") as verify:
            self.assertEqual(pub.audit_closure([ROOT], {ROOT}), local)
            verify.assert_called_once_with(pub.UPSTREAM, pub.UPSTREAM_KEY, [DEP])

    def test_incomplete_closure(self):
        with patch.object(pub, "path_info", return_value={ROOT: info(references=[DEP])}):
            with self.assertRaises(pub.Rejected):
                pub.audit_closure([ROOT], {ROOT})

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

    def test_independent_gate_admission_when_aggregate_and_peer_failed(self):
        source = {"repository": "mahkoh/jay", "rev": "v2",
                  "license": ["GPL-3.0-only"],
                  "url": "https://github.com/mahkoh/jay/archive/v2.tar.gz"}
        peer_gate = {"path": "/nix/store/" + "5" * 32 + "-peer-gate",
                     "drv": "/nix/store/" + "5" * 32 + "-peer-gate.drv"}
        peer = {"root": {"path": DEP, "drv": DEP + ".drv"},
                "members": [{"path": DEP, "drv": DEP + ".drv"}],
                "gate": peer_gate, "eligible": True, "source": source}
        data = {"validationDrv": VALIDATION_DRV, "policyGate": POLICY_GATE,
                "roots": {"jay": {**CANDIDATE, "source": source}, "peer": peer}}
        # Both binaries are valid; only Jay's exact gate passed. The aggregate
        # output does not exist at all and is never consulted by admission.
        realised = {ROOT, DEP, GATE["path"], POLICY_GATE["path"]}
        graph = {VALIDATION_DRV: DAG | {DEP + ".drv", peer_gate["drv"]},
                 GATE["drv"]: {DRV}, peer_gate["drv"]: {DEP + ".drv"}}
        with patch.object(pub, "registry", return_value=data), \
             patch.object(pub, "valid", side_effect=realised.__contains__), \
             patch.object(pub, "derivation_requisites", side_effect=graph.__getitem__) as deps, \
             patch.object(pub, "source_commit", return_value="new-commit"), \
             patch.object(pub, "audit_closure", return_value={ROOT: info()}) as audit:
            plan = pub.prepare()
            self.assertEqual(plan["commit"], "new-commit")
            self.assertEqual(plan["roots"], [ROOT])
            self.assertEqual(plan["custom"], [ROOT])
            self.assertIn("peer", plan["excluded"])
            self.assertEqual(plan["sources"]["jay"],
                             {"output": ROOT, "members": [ROOT], "gate": GATE, **source})
            self.assertEqual([call.args[0] for call in deps.call_args_list],
                             [VALIDATION_DRV, GATE["drv"]])
            audit.assert_called_once_with([ROOT], {ROOT})
            # A broken publication policy is not an unrelated test failure.
            realised.remove(POLICY_GATE["path"])
            with self.assertRaises(pub.Rejected):
                pub.prepare()

    def test_no_publish_on_denied_context(self):
        with patch.dict(os.environ, {**CTX, "GITHUB_EVENT_NAME": "pull_request",
                                    "CACHIX_AUTH_TOKEN": "fixture"}, clear=True), \
             patch.object(pub, "source_commit", return_value="abc"), \
             patch.object(pub, "prepare") as prepare, patch.object(pub.subprocess, "run") as run:
            with self.assertRaises(pub.Rejected):
                pub.publish(Path("unused"), "unused")
            prepare.assert_not_called()
            run.assert_not_called()

    def test_signed_kernel_hit_skips_upload_and_conflict_fails_closed(self):
        plan = {"commit": "abc", "roots": [ROOT], "custom": [ROOT],
                "closure": {ROOT: info()}, "metrics": pub.budget({ROOT: info()}, {ROOT})}
        with tempfile.TemporaryDirectory() as work, \
             patch.dict(os.environ, CTX, clear=True), \
             patch.object(pub, "source_commit", return_value="abc"), \
             patch.object(pub, "prepare_kernel", return_value=plan), \
             patch.object(pub, "cache_policy", return_value={}), \
             patch.object(pub, "verified_remote") as remote, \
             patch.object(pub.subprocess, "run") as run:
            target = Path(work) / "plan.json"
            self.assertEqual(pub.publish(target, "client", kernel=True), plan)
            remote.side_effect = pub.Rejected("conflict")
            with self.assertRaisesRegex(pub.Rejected, "conflict"):
                pub.publish(target, "client", kernel=True)
            run.assert_not_called()

    def test_token_only_reaches_cachix_after_admission(self):
        plan = {"commit": "abc", "validation": ROOT, "roots": [ROOT],
                "custom": [ROOT], "closure": {ROOT: info()}, "excluded": {},
                "metrics": pub.budget({ROOT: info()}, {ROOT})}
        def prepare():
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
            pub.publish(target, "client")
            verify.assert_called_once_with("nix", "store", "verify", "--option", "require-sigs", "true", ROOT)
            args, kwargs = run.call_args
            self.assertEqual(args[0], ["client", "push", "--omit-deriver", pub.CACHE_NAME, ROOT])
            self.assertEqual(kwargs["env"]["CACHIX_AUTH_TOKEN"], "fixture")
            self.assertTrue(target.is_file())


if __name__ == "__main__":
    unittest.main()
