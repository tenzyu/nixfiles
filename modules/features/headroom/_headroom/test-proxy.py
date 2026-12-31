from collections import defaultdict
from contextlib import contextmanager
import http.client
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
from threading import Thread
from urllib.parse import urlsplit

from websockets.sync.client import connect
from websockets.sync.server import serve


@contextmanager
def upstream_requests(upstream):
    target = urlsplit(upstream)
    requests = defaultdict(list)

    def receive(ws):
        assert ws.request.headers["Authorization"] == "Bearer synthetic-local-test"
        request = json.loads(ws.recv(timeout=30))
        for item in request.get("input", []):
            if item.get("role") != "user":
                continue
            content = item["content"]
            if isinstance(content, str):
                requests[content].append((ws.request.path, request))
            else:
                for part in content:
                    if part["type"] == "input_text":
                        requests[part["text"]].append((ws.request.path, request))
        ws.send(json.dumps({
            "type": "response.completed",
            "response": {"id": "resp_1", "status": "completed", "output": []},
        }))

    with serve(receive, target.hostname, target.port) as server:
        worker = Thread(target=server.serve_forever, daemon=True)
        worker.start()
        try:
            yield requests
        finally:
            server.shutdown()
            worker.join(timeout=5)


@contextmanager
def running_proxy(start, ready):
    assert os.environ["HEADROOM_PROTECT_RECENT"] == "4"
    runtime = Path(os.environ["XDG_RUNTIME_DIR"])
    (runtime / "headroom").mkdir()
    probe = shlex.split(ready.replace("%t", str(runtime)))
    proxy = subprocess.Popen(shlex.split(start))
    try:
        subprocess.run(probe, check=True, timeout=45)
        assert (runtime / "headroom/ready").is_file()
        yield urlsplit(probe[-1])
    finally:
        proxy.terminate()
        proxy.wait(timeout=20)


def send_tool_output(url, requests, label, body):
    headers = {"Authorization": "Bearer synthetic-local-test"}
    with connect(f"ws://{url.netloc}/v1/responses", additional_headers=headers, proxy=None) as client:
        client.send(json.dumps({
            "type": "response.create", "model": "mock-model", "stream": True, "store": False,
            "input": [
                {"type": "function_call", "name": "exec_command", "call_id": "call_1", "arguments": "{}"},
                {"type": "function_call_output", "call_id": "call_1", "output": body},
                {"role": "user", "content": label},
            ],
        }))
        assert json.loads(client.recv(timeout=30))["type"] == "response.completed"
    (path, request), = requests.pop(label)
    assert path == "/v1/responses"
    assert request["input"][-1]["content"] == label
    return request["input"][1]["output"]


def compressed_log(url, requests):
    data = "\n".join(f"2026-01-01 INFO server response code=200 id={i}" for i in range(800))
    output = send_tool_output(url, requests, "summarize", data)
    assert len(output) < len(data)
    key = re.search(r"hash=([a-f0-9]+)", output).group(1)
    return data, key


if __name__ == "__main__":
    upstream, start, ready = sys.argv[1:]
    with upstream_requests(upstream) as requests, running_proxy(start, ready) as url:
        data, key = compressed_log(url, requests)
        conn = http.client.HTTPConnection(url.hostname, url.port, timeout=2)
        try:
            conn.request("GET", f"/v1/retrieve/{key}")
            response = conn.getresponse()
            assert response.status == 200
            assert json.load(response)["original_content"] == data
        finally:
            conn.close()
        for label, body in {
            "source": "".join(f"def lookup_{i}(x):\n    return x + {i}\n" for i in range(200)),
            "patch": "diff --git a/x.py b/x.py\n--- a/x.py\n+++ b/x.py\n@@ -1 +1 @@\n-old()\n+new()\n" + "+added()\n" * 500,
            "json": json.dumps({"items": [True, None, {"key": "日本語", "n": list(range(1500))}]}),
        }.items():
            assert send_tool_output(url, requests, label, body) == body, label
        print("Standalone Headroom compressed and recovered logs and preserved structured output")
