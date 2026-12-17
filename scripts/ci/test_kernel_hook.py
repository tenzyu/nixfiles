import socket
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from kernel_hook import Hook


class Notifications(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.pending = Path(work.name) / "pending"

    def request(self, path="/main", length=0):
        client, server = socket.socketpair()
        with client, server:
            client.sendall(
                f"POST {path} HTTP/1.0\r\nContent-Length: {length}\r\n\r\n".encode()
            )
            client.shutdown(socket.SHUT_WR)
            Hook(server, ("100.64.0.7", 1234), self.pending)
            return int(client.recv(1024).split()[1])

    @patch("kernel_hook.subprocess.check_output")
    def test_reject(self, whois):
        self.assertEqual(self.request("/branch"), 404)
        self.assertEqual(self.request(length=1), 400)
        whois.assert_not_called()
        whois.return_value = '{"Node":{"Tags":["tag:nix-kernel-ci-other"]}}'
        self.assertEqual(self.request(), 403)
        whois.side_effect = OSError()
        self.assertEqual(self.request(), 403)
        self.assertFalse(self.pending.exists())

    @patch("kernel_hook.subprocess.check_output")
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
