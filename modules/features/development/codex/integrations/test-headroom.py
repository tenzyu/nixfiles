import asyncio
import json
import os
from pathlib import Path
from collections import defaultdict
import re
import shlex
import subprocess
import sys
from threading import Thread
from urllib.parse import urlsplit

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client
from websockets.sync.client import connect
from websockets.sync.server import serve


upstream, start, ready = sys.argv[1:]
assert os.environ["HEADROOM_PROTECT_RECENT"] == "4"
target = urlsplit(upstream)
runtime = Path(os.environ["XDG_RUNTIME_DIR"])
(runtime / "headroom").mkdir()
config = runtime / "config.toml"
config.write_text(f"""
model_provider = "tenzyu"
[model_providers.tenzyu]
name = "Test"
wire_api = "responses"
supports_websockets = true
requires_openai_auth = false
base_url = "{upstream}"
experimental_bearer_token = "synthetic-local-test"
[model_providers.other]
name = "Other"
wire_api = "responses"
base_url = "{upstream}/other"
""")
config.chmod(0o444)
shadow = runtime / "shadow"
shadow.mkdir()
(shadow / "config.toml").symlink_to(config)
os.environ["CODEX_HOME"] = str(shadow)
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


def turn(prompt, expected_path):
    subprocess.run(
        ["codex", "exec", "--ephemeral", "--skip-git-repo-check", "-m", "mock-model", prompt],
        stdin=subprocess.DEVNULL, check=True, timeout=60,
    )
    observed = requests.pop(prompt, [])
    assert observed, f"Upstream never received {prompt!r}"
    for path, request in observed:
        assert path == expected_path, (prompt, path, expected_path)
        assert request["model"] == "mock-model"


def app_config(provider):
    with subprocess.Popen(
        ["codex", "app-server", "--stdio", "--config", f'model_provider="{provider}"'],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True,
    ) as process:
        try:
            init = {"clientInfo": {"name": "probe", "version": "1"}}
            for i, (method, params) in enumerate([
                ("initialize", init), ("initialized", {}), ("config/read", {}),
            ], 1):
                msg = {"jsonrpc": "2.0", "method": method, "params": params}
                if method != "initialized":
                    msg["id"] = i
                print(json.dumps(msg), file=process.stdin, flush=True)
                if "id" in msg:
                    reply = next(r for r in map(json.loads, process.stdout) if r.get("id") == i)
            return reply["result"]["config"]
        finally:
            process.terminate()


async def retrieve(server, key):
    assert server["enabled_tools"] == ["headroom_retrieve"]
    params = StdioServerParameters(
        command=server["command"], args=server["args"], env=server.get("env", {}),
    )
    async with stdio_client(params) as streams, ClientSession(*streams) as session:
        await session.initialize()
        result = await session.call_tool("headroom_retrieve", {"hash": key})
        return json.loads(result.content[0].text)["original_content"]


with serve(receive, target.hostname, target.port) as server:
    Thread(target=server.serve_forever, daemon=True).start()
    turn("before startup", "/backend-api/codex/responses")
    proxy = subprocess.Popen(shlex.split(start))
    try:
        probe = shlex.split(ready.replace("%t", str(runtime)))
        subprocess.run(probe, check=True, timeout=45)
        turn("proxy ready", "/v1/responses")
        url = urlsplit(probe[-1])
        cfg = app_config("tenzyu")
        assert cfg["model_providers"]["tenzyu"]["base_url"] == f"http://{url.netloc}/v1"
        other = app_config("other")
        assert other["model_providers"][other["model_provider"]]["base_url"] == upstream + "/other"
        assert other["mcp_servers"]["headroom"] == cfg["mcp_servers"]["headroom"]
        alternate = runtime / "alternate"
        alternate.mkdir()
        os.environ["CODEX_HOME"] = str(alternate)
        for text, expected in [
            (config.read_text().replace(upstream, upstream + "/new"), upstream + "/new"),
            (config.read_text().replace("synthetic-local-test", "a.b.c"), upstream),
            (config.read_text().replace("requires_openai_auth = false", "requires_openai_auth = true"), upstream),
        ]:
            (alternate / "config.toml").write_text(text)
            unchanged = app_config("tenzyu")
            assert unchanged["model_providers"]["tenzyu"]["base_url"] == expected
            assert "headroom" not in unchanged.get("mcp_servers", {})
        os.environ["CODEX_HOME"] = str(shadow)
        data = "\n".join(f"2026-01-01 INFO server response code=200 id={i}" for i in range(800))
        headers = {"Authorization": "Bearer synthetic-local-test"}
        with connect(f"ws://{url.netloc}/v1/responses", additional_headers=headers, proxy=None) as client:
            client.send(json.dumps({
                "type": "response.create", "model": "mock-model", "stream": True, "store": False,
                "input": [
                    {"type": "function_call", "name": "exec_command", "call_id": "call_1", "arguments": "{}"},
                    {"type": "function_call_output", "call_id": "call_1", "output": data},
                    {"role": "user", "content": "summarize"},
                ],
            }))
            assert json.loads(client.recv(timeout=30))["type"] == "response.completed"
        (path, request), = requests.pop("summarize")
        assert path == "/v1/responses"
        assert request["input"][-1]["content"] == "summarize"
        output = request["input"][1]["output"]
        assert len(output) < len(data)
        key = re.search(r"hash=([a-f0-9]+)", output).group(1)
        assert asyncio.run(retrieve(cfg["mcp_servers"]["headroom"], key)) == data
        for label, body in {
            "source": "".join(f"def lookup_{i}(x):\n    return x + {i}\n" for i in range(200)),
            "patch": "diff --git a/x.py b/x.py\n--- a/x.py\n+++ b/x.py\n@@ -1 +1 @@\n-old()\n+new()\n" + "+added()\n" * 500,
            "json": json.dumps({"items": [True, None, {"key": "日本語", "n": list(range(1500))}]}),
        }.items():
            with connect(f"ws://{url.netloc}/v1/responses", additional_headers=headers, proxy=None) as client:
                client.send(json.dumps({
                    "type": "response.create", "model": "mock-model", "stream": True, "store": False,
                    "input": [
                        {"type": "function_call", "name": "exec_command", "call_id": "c", "arguments": "{}"},
                        {"type": "function_call_output", "call_id": "c", "output": body},
                        {"role": "user", "content": label},
                    ],
                }))
                assert json.loads(client.recv(timeout=30))["type"] == "response.completed"
            (_, observed), = requests.pop(label)
            assert observed["input"][1]["output"] == body, label
        print(f"Tool result compressed from {len(data)} to {len(output)} characters")
    finally:
        proxy.terminate()
        proxy.wait(timeout=20)
    turn("after shutdown", "/backend-api/codex/responses")
    server.shutdown()
