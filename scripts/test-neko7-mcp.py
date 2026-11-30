#!/usr/bin/env python3
"""Root-only local MCP smoke test. Uses the actual HTTP endpoint."""
import json
import secrets
import urllib.request
import urllib.error
import sys
from pathlib import Path

URL = "http://127.0.0.1:18787/mcp"

class Client:
    def __init__(self, url=URL, bearer=None):
        self.url = url
        self.bearer = bearer
        self.opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        self.session = None
        self.protocol = "2025-03-26"
        self.request_id = 0
        result = self.call("initialize", {
            "protocolVersion": self.protocol,
            "capabilities": {},
            "clientInfo": {"name": "neko7-smoke", "version": "1"},
        })
        self.protocol = result["protocolVersion"]
        self.call("notifications/initialized", {}, notification=True)

    def call(self, method, params, notification=False):
        self.request_id += 1
        payload = {"jsonrpc": "2.0", "method": method, "params": params}
        if not notification:
            payload["id"] = self.request_id
        headers = {
            "Content-Type": "application/json",
            "Accept": "application/json, text/event-stream",
            "MCP-Protocol-Version": self.protocol,
        }
        if self.session:
            headers["Mcp-Session-Id"] = self.session
        if self.bearer is not None:
            headers["Authorization"] = "Bearer " + self.bearer
        request = urllib.request.Request(self.url, json.dumps(payload).encode(),
                                         headers, method="POST")
        with self.opener.open(request, timeout=60) as response:
            self.session = response.headers.get("Mcp-Session-Id", self.session)
            if notification:
                return None
            if response.headers.get_content_type() == "text/event-stream":
                for line in response:
                    if line.startswith(b"data:"):
                        data = json.loads(line[5:])
                        if data.get("id") == self.request_id:
                            break
                else:
                    raise RuntimeError("missing JSON-RPC response")
            else:
                data = json.load(response)
        if "error" in data:
            raise RuntimeError(data["error"])
        return data["result"]

    def shell(self, command):
        result = self.call("tools/call", {
            "name": "start_process",
            "arguments": {"command": command, "timeout_ms": 10000},
        })
        if result.get("isError"):
            raise RuntimeError(result)
        text = "\n".join(part.get("text", "") for part in result["content"])
        print(text)
        return text

def main():
    if sys.argv[1:] not in ([], ["--private"]):
        sys.exit("Usage: test-neko7-mcp.py [--private]")
    url, bearer = URL, None
    if sys.argv[1:]:
        url = "http://mcp.neko7.internal:18788/mcp"
        bearer = Path("/var/lib/neko7-mcp-credentials/bearer").read_text().strip()
        opener = urllib.request.build_opener(urllib.request.ProxyHandler({}))
        for method in ("POST", "GET", "DELETE"):
            for header in ({}, {"Authorization": "Bearer invalid"}):
                req = urllib.request.Request(url, b"{}" if method == "POST" else None, header, method=method)
                try:
                    with opener.open(req, timeout=5):
                        raise AssertionError("Unauthorized private origin returned success")
                except urllib.error.HTTPError as exc:
                    assert exc.code == 401, (method, exc.code)
        print("PASS: Supergateway rejects missing and invalid bearer")
    client = Client(url, bearer)
    names = {t["name"] for t in client.call("tools/list", {})["tools"]}
    assert {"start_process", "read_process_output", "read_file"} <= names, names
    marker = secrets.token_hex(12)
    # Marker emitted only after the negative controls and write succeed.
    command = (
        'set -eu; test "$(id -un)" = neko7-mcp; '
        'test "$(hostname)" = neko7; '
        'test "$HOME" = /var/lib/neko7-mcp; '
        'test ! -e /home/tenzyu; test ! -e /root/.ssh; '
        'test ! -e /run/secrets; test ! -e /run/docker.sock; '
        'test ! -e /var/lib/sops-nix/key.txt; '
        'test ! -e /etc/shadow; test -w /nix/store; '
        'test ! -e /nix/var/nix/daemon-socket/socket; '
        'test "$NIX_REMOTE" = local; '
        'test ! -e /run/wrappers/bin/sudo; '
        'mkdir -p "$HOME/workspace"; '
        f'printf %s {marker} > "$HOME/workspace/.mcp-smoke"; '
        'cat "$HOME/workspace/.mcp-smoke"'
    )
    assert marker in client.shell(command).splitlines(), "local smoke failed"
    assert marker in Client(url, bearer).shell('cat "$HOME/workspace/.mcp-smoke"').splitlines(), "persistence failed"
    print("PASS: local MCP handshake, discovery, invocation and reconnection")

if __name__ == "__main__":
    main()
