import copy
import unittest

from package_updates import (POLICY, allowed_paths, branch, checked_target, choose,
                             release_url, replace_hash, tag_version, unchanged_inputs, version_key)


class UpdatePolicyTests(unittest.TestCase):
    def release(self, name="zex", version="1.5.0", **kwargs):
        p = POLICY[name]
        result = {"tag_name": p["prefix"] + version, "draft": False,
                  "prerelease": False, "assets": []}
        if p["kind"] == "binary":
            result["assets"] = [{"name": p["asset"].format(version=version),
                                 "browser_download_url": release_url(p, version),
                                 "digest": "sha256:" + "a" * 64}]
        result.update(kwargs)
        return result

    def test_numeric(self):
        self.assertGreater(version_key("26.10.0"), version_key("26.9.0"))
        with self.assertRaises(ValueError):
            version_key("1.0.0-rc.1")

    def test_no_rebuild_on_same_or_older(self):
        self.assertIsNone(choose("zex", POLICY["zex"], "1.5.0", self.release()))
        self.assertIsNone(choose("zex", POLICY["zex"], "2.0.0", self.release()))

    def test_prerelease_draft(self):
        for key in ("draft", "prerelease"):
            self.assertIsNone(choose("zex", POLICY["zex"], "1.4.0",
                                     self.release(**{key: True})))

    def test_exact_asset(self):
        release = self.release()
        target = choose("zex", POLICY["zex"], "1.4.0", release)
        self.assertEqual(target["version"], "1.5.0")
        self.assertEqual(branch(target), "automation/package-zex-1.5.0")
        self.assertEqual(allowed_paths(target), {"pkgs/zex/package.nix"})
        with self.assertRaises(ValueError):
            choose("zex", POLICY["zex"], "1.4.0", self.release(assets=[]))
        release["assets"][0]["browser_download_url"] = "https://example.invalid/file"
        with self.assertRaises(ValueError):
            choose("zex", POLICY["zex"], "1.4.0", release)

    def test_flat_hash_rewrite(self):
        old = "sha256-" + "A" * 43 + "="
        new = "sha256-" + "B" * 43 + "="
        line = f'hash = "{old}";'
        self.assertEqual(replace_hash(line, old, new), f'hash = "{new}";')
        for text in ("", line + line):
            with self.assertRaises(ValueError):
                replace_hash(text, old, new)
        with self.assertRaises(ValueError):
            replace_hash(line, old, "not-a-hash")

    def test_flake_and_source(self):
        target = choose("skwir", POLICY["skwir"], "0.9.1", self.release("skwir", "0.9.2"))
        self.assertEqual(allowed_paths(target), {"flake.nix", "flake.lock", "pkgs/skwir/package.nix"})
        aviary = choose("aviary", POLICY["aviary"], "0.3.0", self.release("aviary", "0.4.0"))
        self.assertEqual(allowed_paths(aviary), {"flake.nix", "flake.lock"})
        self.assertEqual(tag_version("3.3.2", POLICY["cclip"]), "3.3.2")
        self.assertEqual(choose("cclip", POLICY["cclip"], "3.3.1",
                                self.release("cclip", "3.3.2"))["version"], "3.3.2")

    def test_reject_malformed_target(self):
        for target in ({"name": "../bad", "old": "1.0", "version": "2.0"},
                       {"name": "zex", "old": "2.0", "version": "1.0"},
                       {"name": "zex", "old": "1.0", "version": "2.0; evil"}):
            with self.assertRaises(ValueError):
                checked_target(target)

    def test_lock_scope(self):
        old = {"root": "root", "nodes": {
            "root": {"inputs": {"skwir": "a", "other": "b"}},
            "a": {"locked": {"rev": "old"}},
            "b": {"locked": {"rev": "unchanged"}, "inputs": {"dep": "c"}},
            "c": {"locked": {"rev": "dep"}},
        }}
        new = copy.deepcopy(old)
        new["nodes"]["a"]["locked"]["rev"] = "new"
        new["nodes"]["c2"] = new["nodes"].pop("c")
        new["nodes"]["b"]["inputs"]["dep"] = "c2"
        self.assertTrue(unchanged_inputs(old, new, "skwir"))
        new["nodes"]["c2"]["locked"]["rev"] = "changed"
        self.assertFalse(unchanged_inputs(old, new, "skwir"))


if __name__ == "__main__":
    unittest.main()
