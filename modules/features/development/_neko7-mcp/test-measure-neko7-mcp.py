#!/usr/bin/env python3
"""Independent fixture for MCP measurements."""
import importlib.util
import json
import subprocess
import sys
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("sampler", sys.argv.pop(1))
sampler = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sampler)


class TopologyTest(unittest.TestCase):
    def test_listener_and_its_slice_are_observed(self):
        with patch.object(sampler, "show", return_value={"Slice": "custom.slice"}):
            units = sampler.discover_units()
        self.assertEqual(units, (sampler.LISTENER, "custom.slice"))
        sample = {"units": dict.fromkeys(units)}
        sample["units"][sampler.LISTENER] = {"pids.current": 3, "pids.events": {}, "memory.events": {}}
        self.assertEqual(sampler.summarize([sample], units)[sampler.LISTENER]["pids.current"]["max"], 3)

    def test_stateless_listener_identity_and_restart_evidence(self):
        script = '/nix/store/new-runtime/neko7-mcp-http.mjs'
        props = {
            "MainPID": "42", "NRestarts": "2",
            "ExecStart": "{ path=/nix/store/runtime-script ; argv[]=runtime-script /secret/token ; }",
        }
        def read(path):
            if str(path) == "/nix/store/runtime-script":
                return f"exec node {script} /secret/bearer"
            if path.name == "cmdline":
                return f"node\0{running}\0/secret/bearer\0" if running else None
            raise AssertionError(f"unexpected read: {path}")

        for running, matches in [(script, True), (script.replace("new", "old"), False), (None, None)]:
            with self.subTest(running=running), patch.object(sampler, "show", return_value=props.copy()), \
                    patch.object(sampler, "read", side_effect=read):
                observed = sampler.effective_config(sampler.LISTENER)
                self.assertEqual(observed["declared_closure"], "/nix/store/new-runtime")
                self.assertIs(observed["closure_matches"], matches)
                self.assertEqual(observed["NRestarts"], "2")
                self.assertNotIn("/secret", json.dumps(observed))

    def test_journal_counts_only_known_events_in_window(self):
        messages = [
            "neko7 MCP startup failed",
            "neko7 MCP ready; one shared backend",
            "neko7 MCP backend disconnected; restarting service",
            "neko7 MCP ready; one shared backend",
            "unrelated sensitive message",
            "neko7 MCP listener failed",
        ]
        lines = "\n".join(json.dumps({"MESSAGE": m, "__REALTIME_TIMESTAMP": str((i + 1) * 1000000)})
                          for i, m in enumerate(messages))
        with patch.object(sampler.subprocess, "run", return_value=subprocess.CompletedProcess([], 0, stdout=lines)):
            result = sampler.journal_events(1.5, 5.5)
        self.assertEqual(result["counts"], {"backend_ready": 2, "backend_disconnected": 1})
        self.assertNotIn("sensitive", json.dumps(result))

    def test_unavailable_journal_is_not_an_empty_window(self):
        with patch.object(sampler.subprocess, "run", return_value=subprocess.CompletedProcess([], 1)):
            self.assertEqual(sampler.journal_events(0, 5), {"available": False})


if __name__ == "__main__":
    unittest.main()
