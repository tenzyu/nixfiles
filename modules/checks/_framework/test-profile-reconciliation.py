import importlib.util
import os
from pathlib import Path
import shlex
import socket
import subprocess
import tempfile
import unittest
from unittest.mock import patch


script = Path(__file__).resolve().parents[2] / "framework/_configurations/apply-files.py"
spec = importlib.util.spec_from_file_location("apply_files", script)
profile = importlib.util.module_from_spec(spec)
spec.loader.exec_module(profile)


class ProfileReconciliation(unittest.TestCase):
    def setUp(self):
        temporary = tempfile.TemporaryDirectory(prefix="profile-")
        self.addCleanup(temporary.cleanup)
        self.home = Path(temporary.name)
        self.state = self.home / "current.json"
        self.pending = self.home / "pending.json"
        self.runtime = self.home / "run"
        (self.runtime / "systemd").mkdir(parents=True)
        self.control = socket.socket(socket.AF_UNIX)
        self.addCleanup(self.control.close)
        self.unit_directory = self.home / ".config/systemd/user"
        self.commands = []
        self.fragments = {}
        self.active = {"default.target", "external.service"}
        self.environment = {"EXTERNAL": "keep"}
        self.failure = None
        self.addCleanup(patch.stopall)
        patch.object(profile, "manager_runtime", return_value=self.runtime).start()
        patch.object(profile.subprocess, "run", side_effect=self.systemctl).start()

    def systemctl(self, argv, *, env, text, check=False, stdout=None):
        self.assertTrue(text)
        self.assertEqual(env["XDG_RUNTIME_DIR"], str(self.runtime))
        self.assertEqual(argv[:2], ["systemctl", "--user"])
        command, *args = [arg for arg in argv[2:] if arg != "--"]
        result = subprocess.CompletedProcess(argv, 0, "")
        if command == "is-active":
            result.returncode = 0 if args[-1] in self.active else 3
        elif command == "show":
            name = args[-1]
            fragment = self.fragments.get(name, "")
            result.stdout = fragment + "\n"
        else:
            self.commands.append((command, *args))
            if command == "daemon-reload":
                for path in self.unit_directory.glob("*.service"):
                    if path.is_symlink():
                        self.fragments[path.name] = str(path)
            elif command == "stop":
                self.active.discard(args[0])
            elif command in ("start", "try-restart"):
                self.active.add(args[0])
            elif command == "set-environment":
                self.environment.update(arg.split("=", 1) for arg in args)
            elif command == "unset-environment":
                for key in args:
                    self.environment.pop(key, None)
            else:
                self.fail(f"unexpected systemctl command: {argv}")
        if (command, *args) == self.failure:
            result.returncode = 1
        if check:
            result.check_returncode()
        return result

    def socket_ready(self):
        self.control.bind(str(self.runtime / "systemd/private"))

    def make_manifest(self, units=None, env=None):
        files = []
        definitions = {}
        for name, version in (units or {}).items():
            source = self.home / f"{name}-{version}"
            source.touch()
            files.append({
                "path": str(self.unit_directory / name),
                "source": str(source),
                "recursive": False,
            })
            definitions[name] = {"source": str(source), "targets": ["default.target"]}
        return {
            "home": str(self.home), "stateDirectory": str(self.home), "directories": [],
            "files": files, "units": definitions, "managerEnvironment": env or {},
        }

    def apply(self, manifest):
        profile.apply(manifest, self.state, "systemctl")

    def replay(self):
        # Exercise the same reconcile-only entry point as the manager's startup unit.
        manifest = self.home / "startup-manifest.json"
        profile.record(manifest, {"home": str(self.home), "stateDirectory": str(self.home)})
        with (
            patch.dict(os.environ, {"HOME": str(self.home)}),
            patch.object(profile.sys, "argv", ["apply-files.py", "--reconcile-only", str(manifest), "systemctl"]),
        ):
            profile.main()

    def test_missing_socket_acks_links_and_startup_replays_manager(self):
        manifest = self.make_manifest({"wanted.service": "1"}, {"NEW": "value"})
        self.apply(manifest)
        current = profile.load(self.state)
        path = self.unit_directory / "wanted.service"
        self.assertTrue(path.is_symlink())
        self.assertEqual(current["links"][str(path)], str(path.resolve()))
        self.assertEqual(current["manager"], {"units": {}, "managerEnvironment": {}})
        self.assertEqual(profile.load(self.pending)["manager"]["managerEnvironment"], {"NEW": "value"})
        self.assertEqual(self.commands, [])

        self.socket_ready()
        self.replay()
        self.assertEqual(self.commands, [
            ("daemon-reload",), ("set-environment", "NEW=value"), ("start", "wanted.service"),
        ])
        self.assertEqual(profile.load(self.state)["manager"]["managerEnvironment"], {"NEW": "value"})
        self.assertFalse(self.pending.exists())
        self.commands.clear()
        self.apply(manifest)
        self.replay()
        self.assertEqual(self.commands, [])

    def test_partial_failure_preserves_ack_and_replays_stops_restarts_and_starts(self):
        self.socket_ready()
        first = self.make_manifest({"changed.service": "1", "retired.service": "1"}, {"VALUE": "old"})
        self.apply(first)
        previous = profile.load(self.state)["manager"]
        second = self.make_manifest({"changed.service": "2", "wanted.service": "1"}, {"VALUE": "new"})
        self.commands.clear()
        self.failure = ("try-restart", "changed.service")
        with self.assertRaises(subprocess.CalledProcessError):
            self.apply(second)
        self.assertEqual(profile.load(self.state)["manager"], previous)
        self.assertTrue(self.pending.exists())
        self.assertEqual(self.environment["VALUE"], "new")
        self.assertIn(("stop", "retired.service"), self.commands)
        self.assertNotIn("wanted.service", self.active)

        # Simulate the failed restart leaving its service stopped.
        self.active.remove("changed.service")
        self.commands.clear()
        self.failure = None
        self.replay()
        self.assertIn(("start", "changed.service"), self.commands)
        self.assertIn(("start", "wanted.service"), self.commands)
        self.assertEqual(self.active, {"changed.service", "wanted.service", "default.target", "external.service"})
        self.assertEqual(profile.load(self.state)["manager"]["managerEnvironment"], {"VALUE": "new"})
        self.assertFalse(self.pending.exists())

    def test_managed_environment_values_and_legacy_upgrade(self):
        self.socket_ready()
        original = self.make_manifest({"native-profile.service": "1"})
        entry = original["files"][0]
        path, source = Path(entry["path"]), entry["source"]
        path.parent.mkdir(parents=True)
        path.symlink_to(source)
        self.active.add("native-profile.service")
        legacy_env = {"REMOVE": "old", "UPDATE": "it's an old = value", "EQUAL": ""}
        self.environment.update(legacy_env)
        profile.record(self.state, {
            "links": {str(path): source},
            "units": original["units"],
            "managerEnvironment": "\n".join(f"printf '%s\\n' {shlex.quote(f'{k}={v}')}" for k, v in legacy_env.items()),
        })
        profile.record(self.pending, {str(path): [source]})
        original["managerEnvironment"] = {"EQUAL": "", "UPDATE": " spaced = new ", "ADD": "added"}
        self.apply(original)

        self.assertEqual(self.commands, [
            ("daemon-reload",), ("unset-environment", "REMOVE"),
            ("set-environment", "ADD=added", "UPDATE= spaced = new "),
        ])
        self.assertEqual(self.environment, {"EXTERNAL": "keep", **original["managerEnvironment"]})
        current = profile.load(self.state)
        self.assertEqual(current["links"], {str(path): source})
        self.assertEqual(current["manager"]["units"]["native-profile.service"]["source"], source)
        self.assertNotIn("units", current)
        self.assertFalse(self.pending.exists())

    def test_failed_generation_rollback_releases_only_attempted_ownership(self):
        self.socket_ready()
        original = self.make_manifest({}, {"VALUE": "old"})
        self.apply(original)
        proposal = self.make_manifest({"attempted.service": "1"}, {"EXTRA": "new", "VALUE": "new"})
        self.failure = ("start", "attempted.service")
        with self.assertRaises(subprocess.CalledProcessError):
            self.apply(proposal)
        self.assertTrue(profile.load(self.pending)["attempted"]["units"])
        self.failure = None
        self.commands.clear()
        self.apply(original)
        self.assertIn(("stop", "attempted.service"), self.commands)
        self.assertNotIn("attempted.service", self.active)
        self.assertEqual(self.environment, {"EXTERNAL": "keep", "VALUE": "old"})
        self.assertFalse(self.pending.exists())

    def test_native_fragment_with_retired_name_is_not_stopped(self):
        self.socket_ready()
        owned = self.make_manifest({"shared-name.service": "1"})
        self.apply(owned)
        # The manager now resolves the name to a native definition.
        self.fragments["shared-name.service"] = "/etc/systemd/user/shared-name.service"
        self.commands.clear()
        self.apply(self.make_manifest())
        self.assertEqual(self.commands, [("daemon-reload",)])
        self.assertIn("shared-name.service", self.active)
        self.assertIn("external.service", self.active)

    def test_interrupted_link_phase_does_not_release_manager_journal(self):
        self.socket_ready()
        manifest = self.make_manifest({"wanted.service": "1"})
        with patch.object(Path, "symlink_to", side_effect=OSError("interrupted link")):
            with self.assertRaisesRegex(OSError, "interrupted link"):
                self.apply(manifest)
        self.assertIn("links", profile.load(self.pending))
        self.replay()
        self.assertEqual(self.commands, [])
        self.apply(manifest)
        self.assertIn("wanted.service", self.active)
        self.assertFalse(self.pending.exists())


if __name__ == "__main__":
    unittest.main()
