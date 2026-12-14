#!/usr/bin/env python3
"""Direct-origin stateless transport/backend continuity acceptance. Not a Portal test."""
import argparse
import concurrent.futures
import http.client
import json
import re
import shlex
import statistics
import time
import uuid
from pathlib import Path
from urllib.parse import urlsplit


class ProtocolError(Exception):
    pass


class MCP:
    def __init__(self, url, bearer):
        self.url = urlsplit(url)
        if self.url.scheme not in ("http", "https") or self.url.username or self.url.password or self.url.fragment:
            raise ValueError("expected an HTTP(S) MCP endpoint without userinfo or fragment")
        self.bearer = bearer
        self.session = None
        self.protocol = None

    def request(self, method, payload=None):
        # Every request opens an independent HTTP connection. No session affinity.
        cls = http.client.HTTPSConnection if self.url.scheme == "https" else http.client.HTTPConnection
        conn = cls(self.url.hostname, self.url.port, timeout=30)
        headers = {
            "Authorization": "Bearer " + self.bearer,
            "Accept": "application/json, text/event-stream",
            "Content-Type": "application/json",
            "Connection": "close",
        }
        if self.session:
            headers["Mcp-Session-Id"] = self.session
        if self.protocol:
            headers["MCP-Protocol-Version"] = self.protocol
        path = self.url.path or "/"
        if self.url.query:
            path += "?" + self.url.query
        try:
            conn.request(method, path, json.dumps(payload) if payload is not None else None, headers)
            res = conn.getresponse()
            if not 200 <= res.status < 300:
                raise ProtocolError("HTTP " + str(res.status))
            sid = res.getheader("Mcp-Session-Id")
            if sid:
                if self.session and self.session != sid:
                    raise ProtocolError("session changed unexpectedly")
                self.session = sid
            if payload is None or "id" not in payload:
                return None
            if "text/event-stream" in (res.getheader("Content-Type") or ""):
                data = []
                while True:
                    line = res.readline()
                    if not line:
                        raise ProtocolError("SSE ended without matching response")
                    if line in (b"\n", b"\r\n"):
                        if data:
                            msg = json.loads(b"\n".join(data))
                            data = []
                            if msg.get("id") == payload["id"]:
                                break
                    elif line.startswith(b"data:"):
                        data.append(line[5:].lstrip().rstrip(b"\r\n"))
            else:
                msg = json.loads(res.read())
            if msg.get("id") != payload["id"] or "error" in msg:
                raise ProtocolError("JSON-RPC response mismatch or error")
            return msg["result"]
        finally:
            conn.close()

    def rpc(self, method, params):
        return self.request("POST", {"jsonrpc": "2.0", "id": uuid.uuid4().hex,
                                     "method": method, "params": params})

    def open(self):
        result = self.rpc("initialize", {"protocolVersion": "2025-11-25", "capabilities": {},
                                         "clientInfo": {"name": "neko7-acceptance", "version": "1"}})
        self.protocol = result["protocolVersion"]
        if self.session is not None:
            raise ProtocolError("expected stateless endpoint")
        self.request("POST", {"jsonrpc": "2.0", "method": "notifications/initialized"})
        return result

    def close(self):
        if self.session:
            self.request("DELETE")

    def tool(self, name, arguments):
        result = self.rpc("tools/call", {"name": name, "arguments": arguments})
        output = "\n".join(c["text"] for c in result.get("content", []) if c["type"] == "text")
        if result.get("isError"):
            if "No session found for PID" in output:
                raise ProtocolError("registry_miss")
            raise ProtocolError("tool_error")
        return output, result.get("structuredContent", {})


def start(client, command, wait=100):
    output, fields = client.tool("start_process", {"command": command, "timeout_ms": wait})
    pid = fields.get("pid")
    if pid is None:
        match = re.search(r"Process started with PID (\d+)", output)
        pid = int(match[1]) if match else None
    if not isinstance(pid, int) or pid <= 0:
        raise ProtocolError("missing valid PID")
    return pid, output


def trial(client, duration, expected, late=False):
    token = "probe_" + uuid.uuid4().hex
    marks = [token + "_begin", token + "_stderr", token + "_日本語", token + "_end"]
    cmd = (
        f"printf '%s\\n' {shlex.quote(marks[0])}; sleep {duration}; "
        f"printf '%s\\n' {shlex.quote(marks[1])} >&2; "
        f"printf '%s\\n' {shlex.quote(marks[2])} {shlex.quote(marks[3])}; exit {expected}"
    )
    t0 = time.monotonic()
    record = {"duration_s": duration, "expected_exit": expected, "late_read": late}
    try:
        pid, first = start(client, cmd, 5000 if duration == 0 else 100)
        record["start_ms"] = round((time.monotonic() - t0) * 1000, 2)
        if late:
            # Deliberately force the first read to occur after exit.
            time.sleep(duration + 0.5)
        seen = first
        deadline = t0 + duration + 35
        while time.monotonic() < deadline:
            read, _ = client.tool("read_process_output", {"pid": pid, "timeout_ms": 2000,
                                                           "offset": 0, "length": 100})
            seen += "\n" + read
            match = re.search(r"Process completed with exit code (-?\d+)", read)
            if match:
                record["actual_exit"] = int(match[1])
                # Independent tail read checks retained output, not just initial response.
                tail, _ = client.tool("read_process_output", {"pid": pid, "offset": -100, "length": 100})
                record["missing_markers"] = [m for m in marks if m not in tail]
                tokens = set(re.findall(r"probe_[0-9a-f]{32}", seen + "\n" + tail))
                record["foreign_markers"] = len(tokens - {token})
                record["ok"] = (record["actual_exit"] == expected and not record["missing_markers"]
                                and not record["foreign_markers"])
                break
        else:
            raise ProtocolError("completion_not_observed")
    except Exception as exc:
        # Don't print command output, bearer, headers, or untrusted exception text.
        record.update(ok=False, error=str(exc) if isinstance(exc, ProtocolError) else type(exc).__name__)
    record["total_ms"] = round((time.monotonic() - t0) * 1000, 2)
    return record


def pagination(client):
    token = "page_" + uuid.uuid4().hex
    args = " ".join(shlex.quote(f"{token}_{i:02d}") for i in range(12))
    pid, _ = start(client, "printf '%s\\n' " + args, 5000)
    read, _ = client.tool("read_process_output", {"pid": pid, "offset": 1, "length": 3})
    return all(f"{token}_{i:02d}" in read for i in range(1, 4)) and all(
        f"{token}_{i:02d}" not in read for i in (0, 4, 5, 6, 7, 8, 9, 10, 11))


def backend_continuity(client, url, bearer):
    marker = "cross_connection_" + uuid.uuid4().hex
    pid, _ = start(client, "printf '%s\\n' " + shlex.quote(marker), 5000)
    other = MCP(url, bearer)
    other.open()
    output, _ = other.tool("read_process_output", {"pid": pid, "timeout_ms": 100, "offset": 0, "length": 100})
    return marker in output


def churn(url, bearer, count):
    # Deliberately abandon initialized clients without DELETE. No child
    # allocation is allowed per initialize. The VM checks real process count.
    for _ in range(count):
        MCP(url, bearer).open()
    return count


def transport_controls(url, bearer):
    u = urlsplit(url)
    cls = http.client.HTTPSConnection if u.scheme == "https" else http.client.HTTPConnection
    def status(method, headers, body=None):
        conn = cls(u.hostname, u.port, timeout=15)
        try:
            conn.request(method, u.path or "/", body, headers)
            return conn.getresponse().status
        finally:
            conn.close()
    auth = {"Authorization": "Bearer " + bearer}
    return (status("GET", {}) == 401
            and status("GET", auth) == 405
            and status("DELETE", auth) == 405
            and status("POST", {**auth, "Mcp-Session-Id": "obsolete"}, "{}") == 404
            and status("POST", {**auth, "Origin": "https://untrusted.invalid"}, "{}") == 403)


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--endpoint", required=True)
    ap.add_argument("--bearer-file", type=Path, required=True)
    ap.add_argument("--count", type=int, default=100)
    ap.add_argument("--churn", type=int, default=128)
    ap.add_argument("--parallel", type=int, choices=range(1, 5), default=4)
    ap.add_argument("--output", type=Path, required=True)
    args = ap.parse_args()
    if args.count < 1 or args.churn < 0:
        ap.error("count must be positive and churn nonnegative")
    if args.output.exists():
        ap.error("output already exists")
    bearer = args.bearer_file.read_text().strip()
    if not bearer or "\r" in bearer or "\n" in bearer:
        ap.error("invalid bearer")
    client = MCP(args.endpoint, bearer)
    report = {"scope": "direct-origin; not Portal", "trials": [], "count": args.count,
              "parallel": args.parallel, "controls": {}}
    try:
        info = client.open()
        report["server"] = info.get("serverInfo", {})
        report["stateless"] = client.session is None
        report["abandoned_initializations"] = churn(args.endpoint, bearer, args.churn)
        # Only 4 trials in flight, so the bounded completed registry is not intentionally overflowed.
        with concurrent.futures.ThreadPoolExecutor(max_workers=args.parallel) as pool:
            futures = [pool.submit(trial, client, 1, 17 if i % 2 else 0, i % 5 == 0)
                       for i in range(args.count)]
            report["trials"] = [f.result() for f in futures]
        report["controls"]["short"] = trial(client, 0, 0)
        report["controls"]["10s"] = trial(client, 10, 17)
        report["controls"]["60s"] = trial(client, 60, 0)
        report["controls"]["pagination"] = pagination(client)
        report["controls"]["backend_continuity"] = backend_continuity(client, args.endpoint, bearer)
        report["controls"]["transport_admission"] = transport_controls(args.endpoint, bearer)
    except Exception as exc:
        report["fatal"] = str(exc) if isinstance(exc, ProtocolError) else type(exc).__name__
    finally:
        try:
            client.close()
        except Exception as exc:
            report["cleanup_error"] = str(exc) if isinstance(exc, ProtocolError) else type(exc).__name__
        trials = report["trials"]
        report["passed"] = sum(t["ok"] for t in trials)
        report["failed"] = len(trials) - report["passed"]
        report["registry_misses"] = sum(t.get("error") == "registry_miss" for t in trials)
        values = sorted(t["total_ms"] for t in trials)
        if values:
            report["latency_ms"] = {"min": values[0], "median": statistics.median(values),
                                    "p95": values[(95 * len(values) + 99) // 100 - 1],
                                    "max": values[-1]}
        controls = report["controls"]
        report["ok"] = (len(trials) == args.count and report["failed"] == 0
                        and len(controls) == 6 and all(c.get("ok") if isinstance(c, dict) else c
                                                      for c in controls.values())
                        and "fatal" not in report and "cleanup_error" not in report)
        with args.output.open("x") as file:
            json.dump(report, file, ensure_ascii=False, indent=2)
            file.write("\n")
    print(json.dumps({k: report[k] for k in ("scope", "passed", "failed", "registry_misses", "ok")}))
    return 0 if report["ok"] else 1


if __name__ == "__main__":
    raise SystemExit(main())
