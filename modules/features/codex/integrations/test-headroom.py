import asyncio
from concurrent.futures import ThreadPoolExecutor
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


def portable_launch():
    home = runtime / "read-only home"
    home.mkdir()
    existing = home / ".codex"
    existing.mkdir()
    sentinel = existing / "config.toml"
    sentinel.write_text("# existing user settings")
    auth = existing / "auth.json"
    auth.write_text('{"OPENAI_API_KEY":"fixture-only"}')
    auth.chmod(0o400)
    sentinel.chmod(0o444)
    inherited = home / "other"
    inherited.symlink_to(existing)
    managed_config = runtime / "managed config"
    managed_config.mkdir()
    managed_config.chmod(0o555)
    (home / ".config").symlink_to(managed_config)
    existing.chmod(0o555)
    home.chmod(0o555)
    state = runtime / "private state"
    env = dict(os.environ, HOME=str(home), CODEX_HOME=str(inherited), XDG_STATE_HOME=str(state))
    env.pop("NIXFILES_CODEX_MANAGED", None)
    env.pop("XDG_CONFIG_HOME", None)

    def launch(*args):
        return subprocess.run(
            ["codex", *args], env=env, check=False, capture_output=True, timeout=30,
        )

    try:
        with ThreadPoolExecutor(2) as pool:
            for result in pool.map(lambda _: launch("--version"), range(2)):
                assert result.returncode == 0, result.stderr
        private = state / "nixfiles-codex"
        assert private.stat().st_mode & 0o777 == 0o700
        assert "headroom_retrieve" in (private / "AGENTS.md").read_text()
        assert "diff-reviewer" in (private / "agents/diff-reviewer.toml").read_text()
        result = launch("features", "list")
        assert result.returncode == 0, result.stderr
        assert (home / ".config").readlink() == managed_config
        assert not list(managed_config.iterdir())
        assert not (private / "hooks.json").exists()
        assert not (private / "auth.json").exists()
        assert sentinel.read_text() == "# existing user settings"
        assert inherited.readlink() == existing
        assert auth.read_text() == '{"OPENAI_API_KEY":"fixture-only"}'
        assert set(existing.iterdir()) == {sentinel, auth}

        private_guide = private / "AGENTS.md"
        private_guide.unlink()
        private_guide.write_text("owned by caller")
        assert launch("--version").returncode != 0
        assert private_guide.read_text() == "owned by caller"

        occupied = runtime / "occupied"
        occupied.mkdir()
        leaf = occupied / private.name
        leaf.mkdir(mode=0o700)
        env["XDG_STATE_HOME"] = str(occupied)
        assert launch("--version").returncode != 0 and not list(leaf.iterdir())
        leaf.rmdir()
        leaf.symlink_to(existing)
        assert launch("--version").returncode != 0 and leaf.readlink() == existing
        env["XDG_STATE_HOME"] = str(inherited / "state")
        assert launch("--version").returncode != 0 and not (existing / "state").exists()
    finally:
        managed_config.chmod(0o700)
        home.chmod(0o700)
        existing.chmod(0o700)


portable_launch()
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
os.environ["NIXFILES_CODEX_MANAGED"] = "1"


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


def app_config(provider, *flags, codex="codex"):
    with subprocess.Popen(
        [codex, "app-server", "--stdio", "--config", f'model_provider="{provider}"', *flags],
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
disabled_override = "mcp_servers.headroom.enabled=false # off"
disable_headroom = ("--config", headroom_off, "--config", disabled_override)

subprocess.run(["codex", *disable_headroom, "features", "list"], check=True, timeout=30)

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
        assert disabled["command"].endswith("/bin/false")
        assert not disabled.get("args") and not disabled.get("enabled_tools")
        opted_out = os.environ["OPTED_OUT_CODEX"]
        for flags in [(), disable_headroom]:
            native = app_config("tenzyu", *flags, codex=opted_out)
            assert native["model_providers"]["tenzyu"]["base_url"] == upstream
            if flags:
                assert native["mcp_servers"]["headroom"]["enabled"] is False
                assert native["mcp_servers"]["headroom"]["command"] == disabled["command"]
            else:
                assert "headroom" not in native.get("mcp_servers", {})
        other = app_config("other")
        assert other["model_providers"][other["model_provider"]]["base_url"] == upstream + "/other"
        assert "headroom" not in other.get("mcp_servers", {})
        override = app_config("tenzyu", "-c", 'model_providers.tenzyu.requires_openai_auth=true')
        assert override["model_providers"]["tenzyu"]["base_url"] == upstream
        assert "headroom" not in override.get("mcp_servers", {})
        alternate = runtime / "alternate"
        alternate.mkdir()
        os.environ["CODEX_HOME"] = str(alternate)
        cached = app_config("openai", "-c", headroom_off)["mcp_servers"]["headroom"]
        assert cached["enabled"] is False
        assert cached["command"] == disabled["command"]
        for transport in [
            'mcp_servers={headroom={enabled=false,command="caller"}}',
            'mcp_servers.headroom={enabled=false,command="caller"}',
            'mcp_servers.headroom.command="caller"',
        ]:
            custom = app_config("openai", "-c", headroom_off, "-c", transport, "-c", disabled_override)
            assert custom["mcp_servers"]["headroom"]["command"] == "caller"
            assert custom["mcp_servers"]["headroom"]["enabled"] is False
            reset = app_config("openai", "-c", transport, "-c", headroom_off)
            assert reset["mcp_servers"]["headroom"]["command"] == disabled["command"]
        remote = app_config(
            "openai", "-c", headroom_off, '--config=mcp_servers.headroom={enabled=false,url="https://example.invalid"}',
        )
        assert remote["mcp_servers"]["headroom"]["url"] == "https://example.invalid"
        for text, expected in [
            (config.read_text() + '\n[model_providers.tenzyu.http_headers]\nChatGPT-Account-ID="fixture"\n', upstream),
            (config.read_text().replace(upstream, upstream + "/new"), upstream + "/new"),
            (config.read_text().replace("synthetic-local-test", "a.b.c"), upstream),
            (config.read_text().replace("requires_openai_auth = false", "requires_openai_auth = true"), upstream),
        ]:
            (alternate / "config.toml").write_text(text)
            unchanged = app_config("tenzyu")
            assert unchanged["model_providers"]["tenzyu"]["base_url"] == expected
            assert "headroom" not in unchanged.get("mcp_servers", {})
            cached = app_config("tenzyu", *disable_headroom)
            assert cached["model_providers"]["tenzyu"]["base_url"] == expected
            assert cached["mcp_servers"]["headroom"]["enabled"] is False
            assert cached["mcp_servers"]["headroom"]["command"] == disabled["command"]
        (alternate / "config.toml").write_text(config.read_text() + "\n[mcp_servers.headroom]\nenabled=false\n")
        from_file = app_config("tenzyu")
        assert from_file["mcp_servers"]["headroom"]["enabled"] is False
        assert from_file["mcp_servers"]["headroom"]["command"] == disabled["command"]
        assert from_file["model_providers"]["tenzyu"]["base_url"] == upstream
        renamed = config.read_text().replace("tenzyu", "local-test")
        (alternate / "config.toml").write_text(renamed)
        selected = app_config("local-test")
        assert selected["model_providers"]["local-test"]["base_url"] == f"http://{url.netloc}/v1"
        os.environ["CODEX_HOME"] = str(shadow)
        data, key = proxy["compressed_log"](url, requests)
        assert asyncio.run(retrieve(cfg["mcp_servers"]["headroom"], key)) == data
        print("Codex recovered a compressed tool result through the managed MCP adapter")
    (runtime / "headroom/ready").touch()
    turn(requests, "after shutdown", "/backend-api/codex/responses")
    turn(requests, "after shutdown, MCP disabled", "/backend-api/codex/responses", *disable_headroom)
    disabled = app_config("tenzyu", f"--config={headroom_off}")["mcp_servers"]["headroom"]
    assert disabled["enabled"] is False
    assert disabled["command"].endswith("/bin/false")
