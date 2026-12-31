from concurrent.futures import ThreadPoolExecutor
import socket
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from notify_hook import Hook
from receive_cache import check_context, notify


class Notifications(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.pending = Path(work.name) / "pending"

    def test_main_only(self):
        env = {"GITHUB_REPOSITORY": "tenzyu/nixfiles", "GITHUB_REF": "refs/heads/main",
               "GITHUB_EVENT_NAME": "push", "GITHUB_SHA": "a" * 40}
        check_context(env, env["GITHUB_SHA"])
        for change in ({"GITHUB_EVENT_NAME": "pull_request"}, {"GITHUB_SHA": "b" * 40},
                       {"GITHUB_REF": "refs/heads/test"}, {"GITHUB_REPOSITORY": "fork/nixfiles"}):
            with self.assertRaises(ValueError):
                check_context(env | change, env["GITHUB_SHA"])

    @patch("notify_hook.authorized", return_value=True)
    def test_sender_queues_main(self, authorized):
        client, server = socket.socketpair()
        server.settimeout(3)
        client.settimeout(3)
        with client, server, ThreadPoolExecutor(max_workers=1) as pool:
            request = pool.submit(Hook, server, ("100.64.0.7", 1234), self.pending)
            with patch("receive_cache.HTTPConnection.connect", lambda conn: setattr(conn, "sock", client)):
                notify("100.64.0.8", 5001, "fixture")
            request.result()
        authorized.assert_called_once_with("100.64.0.7")
        self.assertTrue(self.pending.is_dir())

    def request(self, path="/main", length=0):
        client, server = socket.socketpair()
        with client, server:
            client.sendall(
                f"POST {path} HTTP/1.0\r\nContent-Length: {length}\r\n\r\n".encode()
            )
            client.shutdown(socket.SHUT_WR)
            Hook(server, ("100.64.0.7", 1234), self.pending)
            return int(client.recv(1024).split()[1])

    @patch("notify_hook.subprocess.check_output")
    def test_reject(self, whois):
        self.assertEqual(self.request("/branch"), 404)
        self.assertEqual(self.request(length=1), 400)
        whois.assert_not_called()
        whois.return_value = '{"Node":{"Tags":["tag:nix-kernel-ci-other"]}}'
        self.assertEqual(self.request(), 403)
        whois.side_effect = OSError()
        self.assertEqual(self.request(), 403)
        self.assertFalse(self.pending.exists())

    @patch("notify_hook.subprocess.check_output")
    def test_coalesce(self, whois):
        whois.return_value = '{"Node":{"Tags":["tag:nix-kernel-ci"]}}'
        self.assertEqual(self.request(), 202)
        whois.assert_called_once_with(["tailscale", "whois", "--json", "100.64.0.7"], timeout=5)
        self.assertEqual(self.request(), 202)
        self.pending.rmdir()
        self.assertEqual(self.request(), 202)
        self.assertTrue(self.pending.is_dir())


if __name__ == "__main__":
    unittest.main()
