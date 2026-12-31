from concurrent.futures import ThreadPoolExecutor
import json
import socket
import subprocess
import tempfile
import unittest
from pathlib import Path
from unittest.mock import patch

from notify_hook import Hook
from receive_cache import check_context, notify, receive_outputs

REV = "a" * 40


class Notifications(unittest.TestCase):
    def setUp(self):
        work = tempfile.TemporaryDirectory()
        self.addCleanup(work.cleanup)
        self.queue = Path(work.name)
        self.pending = self.queue / "pending"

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
            request = pool.submit(Hook, server, ("100.64.0.7", 1234), self.queue)
            with patch("receive_cache.HTTPConnection.connect", lambda conn: setattr(conn, "sock", client)):
                notify("100.64.0.8", 5001, "fixture", REV)
            request.result()
        authorized.assert_called_once_with("100.64.0.7")
        self.assertTrue((self.queue / ("pending-" + REV)).is_dir())

    def request(self, path="/main", body=b"", length=None, method="POST"):
        client, server = socket.socketpair()
        with client, server:
            client.sendall(
                f"{method} {path} HTTP/1.0\r\nContent-Length: {len(body) if length is None else length}\r\n\r\n".encode() + body
            )
            client.shutdown(socket.SHUT_WR)
            Hook(server, ("100.64.0.7", 1234), self.queue)
            return int(client.recv(1024).split()[1])

    @patch("notify_hook.subprocess.check_output")
    def test_reject(self, whois):
        self.assertEqual(self.request("/branch"), 404)
        self.assertEqual(self.request(length=1), 400)
        for data in ([], {}, {"rev": "../main"}, {"rev": REV, "command": "run"}, {"rev": 123}):
            self.assertEqual(self.request(body=json.dumps(data).encode()), 400)
        whois.assert_not_called()
        whois.return_value = '{"Node":{"Tags":["tag:nix-kernel-ci-other"]}}'
        self.assertEqual(self.request(), 403)
        whois.side_effect = OSError()
        self.assertEqual(self.request(), 403)
        self.assertFalse(self.pending.exists())

    @patch("notify_hook.authorized", return_value=True)
    def test_distinct_pending_revisions(self, _):
        for rev in (REV, REV, "b" * 40):
            self.assertEqual(self.request(body=json.dumps({"rev": rev}).encode()), 202)
        self.assertEqual(len(list(self.queue.iterdir())), 2)
        self.assertEqual(self.request(f"/main/{REV}", method="GET"), 202)
        (self.queue / "current").write_text(REV)
        (self.queue / ("pending-" + REV)).rmdir()
        self.assertEqual(self.request(f"/main/{REV}", method="GET"), 200)

    @patch("receive_cache.request", side_effect=[(400, ""), (202, "")])
    @patch("receive_cache.run", return_value="b" * 40 + "\trefs/heads/main")
    def test_legacy_hook(self, _, request):
        check = notify("ip", 123, "neko7", REV)
        self.assertEqual(request.call_args.args[-1], b"")
        with self.assertRaisesRegex(ValueError, "moved past"):
            check()

    @patch("receive_cache.request", side_effect=[(202, ""), (202, ""), (200, REV),
                                                 (200, "b" * 40), (200, "failed " + REV)])
    @patch("receive_cache.path_info", side_effect=subprocess.CalledProcessError(1, "nix"))
    def test_superseded_wait(self, *_):
        check = notify("ip", 123, "neko7", REV)
        check()  # Pending
        check()  # Active
        for error in ("moved past", "producer failed"):
            with self.assertRaisesRegex(ValueError, error):
                receive_outputs(["path"], "store", "key", wait_seconds=14400, check_revision=check)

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
