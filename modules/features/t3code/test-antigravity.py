import json
import os
from pathlib import Path
import re
import runpy
import shlex
import subprocess
import sys


profile = Path.home() / "providers/antigravity/fixture"
os.environ["GEMINI_HOME"] = str(profile)
config = profile / "config"
settings = profile / "antigravity-acp/settings.json"
settings.parent.mkdir(parents=True)
settings.write_text(json.dumps({"auth": {"type": "oauth-personal"}}))
os.environ.update(AGY_ACP_FORCE_FILE_STORAGE="1", AGY_CLI_FORCE_FILE_TOKEN_STORAGE="1", BROWSER="false")
acp = ["agy", "acp", "--gemini-dir", str(profile), "--app-data-dir", "antigravity-acp"]
assert Path(os.environ["runtime"], "bin/agy").is_file()
subprocess.run(["agy", "--version"], check=True)
with subprocess.Popen(acp, stdin=subprocess.PIPE, stdout=subprocess.PIPE, text=True) as child:
    try:
        print(json.dumps(dict(jsonrpc="2.0", id=1, method="initialize",
                              params=dict(protocolVersion=1, clientCapabilities={}))),
              file=child.stdin, flush=True)
        response = json.loads(child.stdout.readline())["result"]
        assert "oauth-personal" in {method["id"] for method in response["authMethods"]}
        # A real signed-out session must stop before the first model turn.
        print(json.dumps(dict(jsonrpc="2.0", id=2, method="session/new",
                              params=dict(cwd=os.getcwd(), mcpServers=[]))),
              file=child.stdin, flush=True)
        reply = json.loads(child.stdout.readline())
        assert reply["id"] == 2 and reply["error"]["code"] == -32000
    finally:
        child.terminate()
assert json.loads(settings.read_text()) == {"auth": {"type": "oauth-personal"}}
assert not (Path.home() / ".gemini").exists()
subprocess.run(acp + ["--help"], check=True, capture_output=True)
other = profile.with_name("second")
subprocess.run(["agy", "acp", "--gemini-dir", str(other), "--app-data-dir", "antigravity-acp", "--help"],
               env=dict(os.environ, GEMINI_HOME=str(other)), check=True, capture_output=True)
for name in ("AGENTS.md", "hooks.json"):
    assert (other / "config" / name).samefile(config / name)
guide = (config / "AGENTS.md").read_text()
assert len(guide.splitlines()) == 3
assert all(name in guide for name in ("diff-blast", "cce-search", "graphify-search",
                                     "rtk bypass", "headroom_retrieve HASH"))
hooks = json.loads((config / "hooks.json").read_text())["nixfiles"]
for name in ("PreToolUse", "PostToolUse"):
    assert re.fullmatch(hooks[name][0]["matcher"], "run_command")
    assert len(hooks[name][0]["hooks"]) == 1
pre = shlex.split(hooks["PreToolUse"][0]["hooks"][0]["command"])


def invoke(cmd, session="fixture"):
    event = dict(hookEventName="PreToolUse", cwd=os.getcwd(), conversationId=session,
                 toolCall=dict(name="run_command", args=dict(CommandLine=cmd)))
    result = json.loads(subprocess.check_output(pre, text=True, timeout=6, input=json.dumps(event)))
    if "overwrite" in result:
        assert set(result) == {"overwrite"} and set(result["overwrite"]) == {"CommandLine"}
        return {"rewrite": result["overwrite"]["CommandLine"]}
    if result.get("decision") == "deny":
        return {"deny": result["reason"]}
    if result:
        assert set(result) == {"reason"}
        return {"advice": result["reason"]}
    return {}


runpy.run_path(sys.argv[1])["check_pipeline"](invoke, "agy-fixture.json")
assert re.fullmatch(hooks["PreToolUse"][0]["matcher"], "read_file")


def read(**args):
    event = dict(hookEventName="PreToolUse", conversationId="native", cwd=os.getcwd(),
                 toolCall=dict(name="read_file", args=dict(Path="example.py", **args)))
    return json.loads(subprocess.check_output(pre, input=json.dumps(event), text=True))


assert read() == {} and read(StartLine=1, EndLine=2) == {}
assert "reason" in read() and read()["decision"] == "deny"


def post(text, command="build"):
    event = dict(hookEventName="PostToolUse", result=text,
                 toolCall=dict(name="run_command", args=dict(CommandLine=command)))
    cmd = shlex.split(hooks["PostToolUse"][0]["hooks"][0]["command"])
    return json.loads(subprocess.check_output(cmd, input=json.dumps(event), text=True))


logs = "\n".join(f"2026-01-01 INFO server response code=200 id={i}" for i in range(800))
assert post(logs) == {}
(Path.home() / "headroom").mkdir()
proxy = subprocess.Popen(shlex.split(os.environ["ExecStart"]))
try:
    ready = os.environ["ExecStartPost"].replace("%t", str(Path.home()))
    subprocess.run(shlex.split(ready), check=True, timeout=45)
    summary = post(logs)["overwriteResult"]
    key = re.search(r"hash=([0-9a-f]+)", summary)[1]
    assert len(summary) < len(logs)
    assert subprocess.check_output(["headroom_retrieve", key]).decode() == logs
    # Signed-in agy 1.6.4 emits LF metadata and CRLF terminal output.
    metadata = "Created At: 2026-12-30T23:33:54+09:00\nCompleted At: 2026-12-30T23:33:54+09:00\n"
    status = "Command exited with code 0.\n\nCommand output:\n"
    body = "".join(f"2026-01-01 INFO server response code=200 id={i}\r\n" for i in range(130))
    for prefix in (metadata + status, status):
        result = post(prefix + body)["overwriteResult"]
        assert result.startswith(prefix) and len(result) < len(body)
        marker = re.search(r"hash=([0-9a-f]+)", result)[1]
        assert subprocess.check_output(["headroom_retrieve", marker]) == body.encode()
    assert post(status.replace("code 0", "code 1") + body) == {}
    assert post(status + "diff --git a/x b/x\n" + body) == {}
    assert post(status + body, "git status --porcelain") == {}
    for cmd in ("rg --json x", "rtk bypass build", "headroom_retrieve " + key):
        assert post(logs, cmd) == {}
    for text in ("def f():\n    pass\n" * 400, "diff --git a/x b/x\n" + logs, json.dumps([logs])):
        assert post(text) == {}
    print(f"Antigravity logs: {len(logs)} -> {len(summary)} -> original")
finally:
    proxy.terminate()
    proxy.wait(timeout=20)

for conflict, untouched in [("AGENTS.md", "hooks.json"), ("hooks.json", "AGENTS.md")]:
    for name in (conflict, untouched):
        (config / name).unlink(missing_ok=True)
    (config / conflict).write_text("user-owned")
    assert subprocess.run(acp + ["--help"], capture_output=True).returncode != 0
    assert (config / conflict).read_text() == "user-owned"
    assert not (config / untouched).is_symlink()
