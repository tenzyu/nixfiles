import json
from pathlib import Path
import sys
import tempfile
import unittest
from unittest.mock import patch

import persist


class PersistTest(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        base = Path(tmp.name)
        self.root = base / "persist"
        self.system = base / "current"
        self.profiles = base / "profiles"
        self.profiles.mkdir()
        self.active = self.root / "var/lib/iwd"
        self.active.mkdir(parents=True)
        self.old = self.root / "var/lib/iwd-old"
        self.old.mkdir()
        (self.old / "state").touch()
        self.manifest(self.system, "/var/lib/iwd")
        (self.profiles / "system").symlink_to(self.system)
        self.mounts = set()
        self.enterContext(patch.multiple(persist, ROOT=self.root, CURRENT=self.system,
                                         BOOTED=self.system, PROFILES=self.profiles,
                                         mount_paths=lambda: self.mounts))

    def manifest(self, system, path):
        (system / "etc").mkdir(parents=True)
        (system / "etc/preservation.json").write_text(json.dumps([{"owner": "wifi", "path": path}]))

    def remove(self, path, tty=True, answer=None):
        with patch.object(sys, "argv", ["persist", "--remove", str(path)]), \
                patch.object(sys.stdin, "isatty", return_value=tty), \
                patch("builtins.input", side_effect=answer or (lambda _: f"DELETE {path}")):
            persist.main()

    def test_exact_removal(self):
        for path in [self.active, self.old.parent, self.old / "state", self.root]:
            with self.assertRaises(ValueError):
                self.remove(path)
        with self.assertRaises(ValueError):
            self.remove(self.old, tty=False)
        self.remove(self.old)
        self.assertTrue(self.active.is_dir())
        self.assertFalse(self.old.exists())

    def test_root_credentials_are_individual(self):
        keys = self.root / "root/.ssh"
        keys.mkdir(parents=True)
        (keys / "builder").touch()
        (keys / "other").touch()
        with self.assertRaises(ValueError):
            self.remove(keys)
        self.remove(keys / "builder")
        self.assertTrue((keys / "other").exists())

    def test_generations(self):
        previous = self.profiles / "system-3-link"
        self.manifest(previous, "/var/lib/iwd-old/state")
        self.assertIn((self.old / "state", "retained", "wifi@3"), persist.snapshot().rows)
        with self.assertRaises(ValueError):
            self.remove(self.old)
        (previous / "etc/preservation.json").unlink()
        (previous / "etc/neko5-state-layout").touch()
        with self.assertRaises(ValueError):
            self.remove(self.old)

    def test_blocked(self):
        self.mounts.add(self.old / "data")
        with self.assertRaises(ValueError):
            self.remove(self.old)
        self.mounts.clear()
        self.active.rmdir()
        with self.assertRaises(ValueError):
            self.remove(self.old)
        self.active.symlink_to(self.old)
        with self.assertRaises(ValueError):
            self.remove(self.old)

    def test_replaced(self):
        def replace(_):
            self.old.rename(self.root / "moved")
            self.old.mkdir()
            return f"DELETE {self.old}"

        with self.assertRaisesRegex(ValueError, "changed"):
            self.remove(self.old, answer=replace)
        self.assertTrue(self.old.exists())


unittest.main()
