import asyncio
import json
import os
from pathlib import Path
import runpy
import subprocess
import sys

from mcp import ClientSession, StdioServerParameters
from mcp.client.stdio import stdio_client


fixture, upstream, start, ready = sys.argv[1:]
proxy = runpy.run_path(fixture)
runtime = Path(os.environ["XDG_RUNTIME_DIR"])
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


def turn(requests, prompt, expected_path, *flags):
    subprocess.run(
        ["codex", "exec", "--ephemeral", "--skip-git-repo-check", "-m", "mock-model", *flags, prompt],
        stdin=subprocess.DEVNULL, check=True, timeout=60,
    )
    observed = requests.pop(prompt, [])
    assert observed, f"Upstream never received {prompt!r}"
    for path, request in observed:
        assert path == expected_path, (prompt, path, expected_path)
        assert request["model"] == "mock-model"


def app_config(provider, *flags):
    with subprocess.Popen(
        ["codex", "app-server", "--stdio", "--config", f'model_provider="{provider}"', *flags],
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


headroom_off = 'mcp_servers={"headroom"={enabled=false}}'
disable_headroom = ("--config", headroom_off, "--config", "mcp_servers.headroom.enabled=false")

with proxy["upstream_requests"](upstream) as requests:
    turn(requests, "before startup", "/backend-api/codex/responses")
    with proxy["running_proxy"](start, ready) as url:
        turn(requests, "proxy ready", "/v1/responses")
        cfg = app_config("tenzyu")
        assert cfg["model_providers"]["tenzyu"]["base_url"] == f"http://{url.netloc}/v1"
        turn(requests, "proxy ready, MCP disabled", "/v1/responses", *disable_headroom)
        multiple_off = 'mcp_servers={other={enabled=false,command="unused"},"headroom"={enabled=false}}'
        turn(requests, "MCP disabled before delimiter", "/v1/responses", f"-c={multiple_off}", "--")
        disabled = app_config("tenzyu", "--config", headroom_off)["mcp_servers"]["headroom"]
        assert disabled["enabled"] is False
        assert disabled["command"] == cfg["mcp_servers"]["headroom"]["command"]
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
        data, key = proxy["compressed_log"](url, requests)
        assert asyncio.run(retrieve(cfg["mcp_servers"]["headroom"], key)) == data
        print("Codex recovered a compressed tool result through the managed MCP adapter")
    turn(requests, "after shutdown", "/backend-api/codex/responses")
    turn(requests, "after shutdown, MCP disabled", "/backend-api/codex/responses", *disable_headroom)
    disabled = app_config("tenzyu", f"--config={headroom_off}")["mcp_servers"]["headroom"]
    assert disabled["enabled"] is False
    assert disabled["command"] == cfg["mcp_servers"]["headroom"]["command"]
