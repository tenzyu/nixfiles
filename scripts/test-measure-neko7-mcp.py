#!/usr/bin/env python3
"""Independent fixture for loaded systemd worker topology."""
import importlib.util
import sys
import unittest
from unittest.mock import patch

spec = importlib.util.spec_from_file_location("sampler", sys.argv.pop(1))
sampler = importlib.util.module_from_spec(spec)
spec.loader.exec_module(sampler)


class TopologyTest(unittest.TestCase):
    def test_new_profile_is_observed_and_summarized(self):
        fixture = {
            sampler.LISTENER: {"Requires": "sysinit.target neko7-mcp-build.path neko7-mcp-exec-fixture.path",
                               "Slice": "custom-mcp.slice"},
            "neko7-mcp-build.path": {"Triggers": "build.service"},
            "neko7-mcp-exec-fixture.path": {"Triggers": "fixture.service"},
        }
        with patch.object(sampler, "show", side_effect=lambda unit, props: fixture[unit]):
            units = sampler.discover_units()
        self.assertEqual(units, (sampler.LISTENER, "build.service", "fixture.service", "custom-mcp.slice"))
        sample = {"units": dict.fromkeys(units)}
        sample["units"]["fixture.service"] = {"pids.current": 3, "pids.events": {}, "memory.events": {}}
        self.assertEqual(sampler.summarize([sample], units)["fixture.service"]["pids.current"]["max"], 3)

    def test_missing_or_ambiguous_trigger_rejected(self):
        for trigger in ("", "a.service b.service", "a.path", sampler.LISTENER):
            with self.subTest(trigger=trigger), patch.object(
                sampler, "show", side_effect=[
                    {"Requires": "neko7-mcp-exec-fixture.path", "Slice": "custom.slice"},
                    {"Triggers": trigger},
                ]
            ):
                with self.assertRaises(SystemExit):
                    sampler.discover_units()


if __name__ == "__main__":
    unittest.main()
