"""Fixture tests: parse only observed runtime edges and fail closed on gaps."""
import unittest
from unittest.mock import patch
from capability_paths import (endpoint, socket_evidence, bus_names, bus_evidence,
                              collect_paths, activation_transitions, session_prefix)

FIXTURE = """u_str LISTEN 0 128 /run/user/1000/pulse/native 10 * 0 users:(("systemd",pid=1,fd=5))
u_str ESTAB 0 0 /run/user/1000/pulse/native 11 * 12 users:(("pipewire-pulse",pid=50,fd=3))
u_str ESTAB 0 0 * 12 /run/user/1000/pulse/native 11 users:(("Firefox",pid=60,fd=7))
u_str ESTAB 0 0 /run/user/1000/pipewire-0 21 * 22 users:(("pipewire",pid=51,fd=3))
u_str ESTAB 0 0 * 22 /run/user/1000/pipewire-0 999 users:(("racy",pid=61,fd=4))
u_str ESTAB 0 0 /run/user/1000/wayland-1.jay 31 * 0
u_str ESTAB 0 0 /run/user/1001/pulse/native 41 * 42 users:(("other-user",pid=99,fd=1))
u_str ESTAB 0 0 /private/path 52 * 0 users:(("private",pid=100,fd=1))
bad row
"""

class Paths(unittest.TestCase):
    def test_endpoints(self):
        self.assertEqual(endpoint("/var/run/user/1000/wayland-1.jay", 1000), "jay_privileged_wayland")
        self.assertEqual(endpoint("/run/user/1000/wayland-14", 1000), "wayland_regular_or_tagged")
        self.assertIsNone(endpoint("/run/user/1001/pulse/native", 1000))
        self.assertIsNone(endpoint("/run/user/1000/pulse/native-extra", 1000))

    def test_positive_edges_and_missing_reciprocity(self):
        groups = socket_evidence(FIXTURE, 1000, [{"pid": 60, "comm": "Firefox"}])
        self.assertEqual(groups["unparsed_rows"], 1)
        e = groups["endpoints"]
        self.assertEqual(e["pulseaudio_protocol"]["connections"][0]["peer_owners"],
                         [{"pid": 60, "comm": "Firefox"}])
        self.assertEqual(e["pulseaudio_protocol"]["listeners"][0]["owners"][0]["pid"], 1)
        self.assertFalse(e["pipewire_native"]["connections"][0]["peer_matched"])
        self.assertFalse(e["jay_privileged_wayland"]["connections"][0]["peer_matched"])
        self.assertNotIn("private", repr(groups))
        self.assertNotIn("other-user", repr(groups))
        self.assertNotIn("/run/user", repr(groups))

    def test_bus_filter(self):
        self.assertEqual(bus_names("org.freedesktop.secrets 42 secret\norg.freedesktop.portal.Desktop - -\norg.unrelated.private 3 secret"),
                         {"org.freedesktop.secrets": 42, "org.freedesktop.portal.Desktop": None})

    def test_fail_closed_and_no_bus_activation(self):
        calls = []
        def command(args, timeout):
            calls.append(args)
            return {"exit_code": 1, "stdout": "private", "stderr": "private"}
        with patch("capability_paths.Path.is_socket", return_value=False):
            data = collect_paths(command, uid=1000)
        self.assertIn("unavailable", data["unix_sockets"])
        self.assertIn("unavailable", data["session_bus"])
        self.assertEqual(calls, [["ss", "-xapnH"]])
        self.assertNotIn("private", repr(data))

    def test_session_prefix_rejects_wrong_identity(self):
        with patch("os.geteuid", return_value=1000):
            self.assertIsNone(session_prefix(0))
            self.assertIsNone(session_prefix(1001))
            self.assertIn("XDG_RUNTIME_DIR=/run/user/1000", session_prefix(1000))

    def test_unit_transition_not_readiness(self):
        self.assertEqual(activation_transitions({"units": [
            {"Id":"a.service","Type":"simple","ActiveState":"active",
             "InactiveExitTimestampMonotonic":"100","ActiveEnterTimestampMonotonic":"1100"},
            {"Id":"b.service","ActiveState":"inactive",
             "InactiveExitTimestampMonotonic":"100","ActiveEnterTimestampMonotonic":"1100"},
            {"Id":"c.service","ActiveState":"active",
             "InactiveExitTimestampMonotonic":"0","ActiveEnterTimestampMonotonic":"1100"},
        ]}), {"a.service":{"unit_transition_ms":1.0,"type":"simple"}})

if __name__ == "__main__":
    unittest.main()
