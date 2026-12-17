import ipaddress
import json
import socket
import subprocess
import sys
from http.server import BaseHTTPRequestHandler
from pathlib import Path


def authorized(peer):
    if ipaddress.ip_address(peer) not in ipaddress.ip_network("100.64.0.0/10"):
        return False
    try:
        identity = json.loads(
            subprocess.check_output(["tailscale", "whois", "--json", peer], timeout=5)
        )
        tags = identity["Node"]["Tags"]
        return isinstance(tags, list) and "tag:nix-kernel-ci" in tags
    except (OSError, subprocess.SubprocessError, ValueError, KeyError, TypeError):
        return False


class Hook(BaseHTTPRequestHandler):
    def do_POST(self):
        if self.path != "/main":
            return self.send_error(404)
        if self.headers.get_all("Content-Length") != ["0"] or "Transfer-Encoding" in self.headers:
            return self.send_error(400)
        if not authorized(self.client_address[0]):
            return self.send_error(403)
        try:
            self.server.mkdir()
        except FileExistsError:
            # The producer may already have consumed the earlier request.
            pass
        self.send_response(202)
        self.end_headers()


if __name__ == "__main__":
    with socket.socket(fileno=0) as connection:
        connection.settimeout(8)
        Hook(connection, connection.getpeername(), Path(sys.argv[1]))
