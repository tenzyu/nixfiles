import ipaddress
import json
import re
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
        lengths = self.headers.get_all("Content-Length", [])
        if (len(lengths) != 1 or not re.fullmatch("[0-9]{1,3}", lengths[0])
                or int(lengths[0]) > 128 or "Transfer-Encoding" in self.headers):
            return self.send_error(400)
        length = int(lengths[0])
        pending = self.server / "pending"
        if length:
            body = self.rfile.read(length)
            try:
                request = json.loads(body)
            except ValueError:
                return self.send_error(400)
            if (len(body) != length or not isinstance(request, dict) or set(request) != {"rev"}
                    or not isinstance(request["rev"], str) or not re.fullmatch("[0-9a-f]{40}", request["rev"])):
                return self.send_error(400)
            pending = self.server / ("pending-" + request["rev"])
        if not authorized(self.client_address[0]):
            return self.send_error(403)
        pending.mkdir(exist_ok=True)
        self.send_response(202)
        self.end_headers()

    def do_GET(self):
        match = re.fullmatch("/main/([0-9a-f]{40})", self.path)
        if not match:
            return self.send_error(404)
        if not authorized(self.client_address[0]):
            return self.send_error(403)
        rev = match[1]
        if (self.server / ("pending-" + rev)).is_dir():
            self.send_response(202)
            self.end_headers()
            return
        try:
            current = (self.server / "current").read_bytes()
        except FileNotFoundError:
            return self.send_error(503)
        self.send_response(200)
        self.end_headers()
        self.wfile.write(current)


if __name__ == "__main__":
    with socket.socket(fileno=0) as connection:
        connection.settimeout(8)
        Hook(connection, connection.getpeername(), Path(sys.argv[1]))
