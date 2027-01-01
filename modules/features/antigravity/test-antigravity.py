import datetime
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
checks = runpy.run_path(sys.argv[1])
guide_text = (config / "AGENTS.md").read_text()
guide_lines = guide_text.splitlines()
assert len(guide_lines) == 6, guide_lines
checks["check_guide"]("\n".join(guide_lines[:4]), "headroom_retrieve HASH")
assert "exit_plan_mode" in guide_lines[4], guide_lines[4]
assert "task_status" in guide_lines[5], guide_lines[5]
hooks = json.loads((config / "hooks.json").read_text())["nixfiles"]
missing_home = Path.cwd() / "missing-release"
missing_home.mkdir()
missing_env = dict(os.environ, HOME=str(missing_home))


def dispatch(adapter, command, env=None):
    event = dict(hookEventName="PreToolUse", cwd=os.getcwd(), conversationId="variant",
                 toolCall=dict(name="run_command", args=dict(CommandLine=command)))
    return json.loads(subprocess.check_output(adapter, input=json.dumps(event), text=True, timeout=6, env=env))


def handlers(table, event, tool=None):
    if tool is None:
        return table[event]
    return [handler for group in table[event] if re.fullmatch(group["matcher"], tool)
            for handler in group["hooks"]]


dispatch_tools = ("delegate_task", "mcp_t3-code_delegate_task", "mcp__t3_code_direct__delegate_task",
                  "mcp_t3-code_tool_call", "tool_call", "mcp_tool", "call_mcp_tool")
for variant, enabled in (
    ("standaloneAntigravity", True),
    ("alternateOnlyAntigravity", False),
    ("shiftedAntigravity", True),
    ("noHarnessAntigravity", True),
    ("disabledAntigravity", False),
    ("optedOutAntigravity", False),
):
    runtime = Path(os.environ[variant])
    variant_profile = profile.with_name(variant)
    subprocess.run([runtime / "bin/agy", "acp", "--gemini-dir", str(variant_profile), "--help"],
                   env=dict(os.environ, GEMINI_HOME=str(variant_profile)), check=True, capture_output=True)
    variant_config = variant_profile / "config"
    variant_hooks = json.loads((variant_config / "hooks.json").read_text())["nixfiles"]
    assert (runtime / "bin/headroom_retrieve").is_file() == enabled
    variant_guide = (variant_config / "AGENTS.md").read_text()
    assert ("headroom_retrieve" in variant_guide) == enabled
    has_harness = variant != "noHarnessAntigravity"
    assert len(handlers(variant_hooks, "Stop")) == int(has_harness)
    assert len(handlers(variant_hooks, "PostToolUse", "run_command")) == int(enabled)
    for tool in dispatch_tools:
        assert len(handlers(variant_hooks, "PreToolUse", tool)) == 1
        assert len(handlers(variant_hooks, "PostToolUse", tool)) == int(has_harness)
    assert not handlers(variant_hooks, "PostToolUse", "read_file")
    assert ("rtk bypass" in variant_guide) == (variant != "optedOutAntigravity")
    if variant == "standaloneAntigravity":
        assert variant_hooks == hooks
    if variant == "shiftedAntigravity":
        assert "http://127.0.0.1:8793" in variant_hooks["PostToolUse"][0]["hooks"][0]["command"]

    variant_pre = shlex.split(variant_hooks["PreToolUse"][0]["hooks"][0]["command"])
    assert bool(variant_pre[3]) == enabled
    if has_harness:
        missing = dispatch(variant_pre, "git status", missing_env)
        assert missing["decision"] == "deny" and "Harness unavailable" in missing["reason"], missing
    if variant == "noHarnessAntigravity":
        assert dispatch(variant_pre, "nix-eval-jobs --flake .", missing_env)["decision"] == "deny"
        assert dispatch(variant_pre, "git status", missing_env) == {"overwrite": {"CommandLine": "rtk git status"}}
        assert dispatch(variant_pre, "git diff", missing_env) == {}
    if variant == "optedOutAntigravity":
        assert dispatch(variant_pre, "git status") == {}

assert set(hooks) == {"PreToolUse", "PreInvocation", "PostToolUse", "Stop"}
assert hooks["PreInvocation"] == hooks["Stop"] == handlers(hooks, "PostToolUse", "run_command")
pre = shlex.split(handlers(hooks, "PreToolUse", "run_command")[0]["command"])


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


checks["check_pipeline"](invoke, "agy-fixture.json")
for tool_name in ("read_file", "exit_plan_mode", "mcp_t3-code_task_status", "mcp_tool"):
    assert re.fullmatch(hooks["PreToolUse"][0]["matcher"], tool_name), tool_name


def invoke_raw(event, env=None):
    merged_env = None if env is None else dict(os.environ, **env)
    tool = event.get("toolCall", {}).get("name")
    (handler,) = handlers(hooks, event["hookEventName"], tool)
    assert handler["type"] == "command"
    return json.loads(
        subprocess.check_output(shlex.split(handler["command"]), input=json.dumps(event),
                                text=True, timeout=6, env=merged_env)
    )


audit_file = Path(os.environ["XDG_CACHE_HOME"]) / "agent-hooks" / "audit.jsonl"
orch_dir = Path.cwd() / "orch"
artifact_dir = orch_dir / "artifacts"
transcript = orch_dir / "transcript.jsonl"
transcript_full = orch_dir / "transcript_full.jsonl"
orch_dir.mkdir()


def write_jsonl(target, rows):
    target.write_text("".join(json.dumps(row) + "\n" for row in rows), encoding="utf-8")


# 1. exit_plan_mode echo deduplication
short_plan = "1. Edit a.py\n2. Run pytest\n"
assert invoke_raw({
    "hookEventName": "PreToolUse",
    "stepIdx": 10,
    "artifactDirectoryPath": str(artifact_dir),
    "toolCall": {"name": "exit_plan_mode", "args": {"plan": short_plan}},
}) == {}

long_plan = "# Plan\n" + ("- Inspect and update module behavior cleanly.\n" * 60)
assert invoke_raw({
    "hookEventName": "PreToolUse",
    "stepIdx": 11,
    "toolCall": {"name": "exit_plan_mode", "args": {"plan": long_plan}},
}) == {}

assert invoke_raw({
    "hookEventName": "PreToolUse",
    "stepIdx": 12,
    "artifactDirectoryPath": str(artifact_dir),
    "toolCall": {"name": "exit_plan_mode", "args": {"plan": long_plan}},
}, env={"AGENT_HOOKS_OBSERVE_ONLY": "1"}) == {}
last_audit = json.loads(audit_file.read_text().splitlines()[-1])
assert last_audit["hook"] == "exit_plan_mode" and last_audit["observe"] is True, last_audit
assert not (artifact_dir / "scratch" / "plan-12.md").exists()

plan_res = invoke_raw({
    "hookEventName": "PreToolUse",
    "stepIdx": 13,
    "artifactDirectoryPath": str(artifact_dir),
    "toolCall": {"name": "exit_plan_mode", "args": {"plan": long_plan}},
})
backup_path = artifact_dir / "scratch" / "plan-13.md"
assert backup_path.read_text(encoding="utf-8") == long_plan
assert "overwrite" in plan_res and str(backup_path) in plan_res["overwrite"]["plan"], plan_res
assert len(plan_res["overwrite"]["plan"]) < 400

# 2. mcp_t3-code_task_status and mcp_tool deduplication
base_rows = [
    {
        "type": "USER_INPUT",
        "content": (
            "<USER_REQUEST>\n"
            "Delegated task task-inline (Audit 1/2) in child thread child-1 [completed]:\n"
            "Full inline result.\n"
            "</USER_REQUEST>"
        ),
    },
    {
        "type": "USER_INPUT",
        "content": (
            "<USER_REQUEST>\n"
            "Delegated task task-large (Audit 2/2) in child thread child-2 [completed]. "
            "Use task_status with taskId task-large to read the result.\n"
            "</USER_REQUEST>"
        ),
    },
]
write_jsonl(transcript, base_rows)
assert invoke_raw({
    "hookEventName": "PreToolUse",
    "transcriptPath": str(transcript),
    "toolCall": {"name": "mcp_t3-code_task_status", "args": {"taskId": "task-inline"}},
})["decision"] == "deny"
for wrapper, key in (("mcp_tool", "toolName"), ("mcp_t3-code_tool_call", "name")):
    args = {key: "task_status", "arguments": json.dumps({"taskId": "task-inline"})}
    assert invoke_raw({
        "hookEventName": "PreToolUse",
        "transcriptPath": str(transcript),
        "toolCall": {"name": wrapper, "args": json.dumps(args)},
    })["decision"] == "deny"
assert invoke_raw({
    "hookEventName": "PreToolUse",
    "transcriptPath": str(transcript),
    "toolCall": {"name": "mcp_t3-code_task_status", "args": {"taskId": "task-inline"}},
}, env={"AGENT_HOOKS_OBSERVE_ONLY": "1"}) == {}
assert invoke_raw({
    "hookEventName": "PreToolUse",
    "transcriptPath": str(transcript),
    "toolCall": {"name": "mcp_t3-code_task_status", "args": {"taskId": "task-large"}},
}) == {}
assert invoke_raw({
    "hookEventName": "PreToolUse",
    "transcriptPath": str(transcript),
    "toolCall": {"name": "mcp_t3-code_task_status", "args": {"taskId": "task-unseen"}},
}) == {}

# Allowed after CHECKPOINT
write_jsonl(transcript, base_rows + [{"type": "CHECKPOINT", "content": "compacted"}])
assert invoke_raw({
    "hookEventName": "PreToolUse",
    "transcriptPath": str(transcript),
    "toolCall": {"name": "mcp_t3-code_task_status", "args": {"taskId": "task-inline"}},
}) == {}

# Allowed after t3_thread_send follow-up on childThreadId
write_jsonl(transcript, base_rows + [{
    "type": "PLANNER_RESPONSE",
    "tool_calls": [{
        "name": "mcp_t3-code_tool_call",
        "args": {"name": "t3_thread_send", "arguments": {"threadId": "child-1", "message": "follow up"}},
    }],
}])
assert invoke_raw({
    "hookEventName": "PreToolUse",
    "transcriptPath": str(transcript),
    "toolCall": {"name": "mcp_t3-code_task_status", "args": {"taskId": "task-inline"}},
}) == {}

# 3. PreInvocation parallel-wave barrier
now_iso = datetime.datetime.now(datetime.timezone.utc).isoformat()
old_iso = (datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(seconds=1200)).isoformat()


def make_batch_rows(created_at, titles=("A", "B", "C")):
    tcs = [{"name": "mcp_t3-code_delegate_task", "args": {"title": t, "mode": "async"}} for t in titles]
    gens = [
        {
            "type": "GENERIC",
            "content": "Created At: x\n" + json.dumps({
                "taskId": f"t-{i+1}",
                "status": "starting",
                "link": f"[{titles[i]}](t3-thread://v2/x/y)",
            }),
        }
        for i in range(len(titles))
    ]
    return [{"type": "PLANNER_RESPONSE", "created_at": created_at, "tool_calls": tcs}] + gens


def notice(task_id, title="A", status="completed", body="ok"):
    if body is None:
        return f"Delegated task {task_id} ({title}) in child thread c-{task_id} [{status}]. Use task_status."
    return f"Delegated task {task_id} ({title}) in child thread c-{task_id} [{status}]:\n{body}"


# Prefer transcript_full.jsonl over truncated transcript.jsonl
write_jsonl(transcript, make_batch_rows(now_iso) + [
    {"type": "USER_INPUT", "content": "<USER_REQUEST>\n" + notice("t-1") + "\n</USER_REQUEST>"},
])
write_jsonl(transcript_full, make_batch_rows(now_iso) + [
    {"type": "USER_INPUT", "content": "<USER_REQUEST>\n" + notice("t-1") + "\n\n" + notice("t-2") + "\n</USER_REQUEST>"},
])
assert invoke_raw({
    "hookEventName": "PreInvocation",
    "invocationNum": 0,
    "transcriptPath": str(transcript),
    "lastUserInput": f"<USER_REQUEST>\n{notice('t-1')}\n</USER_REQUEST>",
}) == {"terminationBehavior": "terminate"}
assert invoke_raw({
    "hookEventName": "PreInvocation",
    "invocationNum": 0,
    "transcriptPath": str(transcript),
    "lastUserInput": f"<USER_REQUEST>\n{notice('t-1')}\n\n{notice('t-2')}\n</USER_REQUEST>",
}) == {"terminationBehavior": "terminate"}
# 3/3 arrives -> wake
assert invoke_raw({
    "hookEventName": "PreInvocation",
    "invocationNum": 0,
    "transcriptPath": str(transcript),
    "lastUserInput": f"<USER_REQUEST>\n{notice('t-3')}\n</USER_REQUEST>",
}) == {}
# Coalesced 2+3 arrives when only 1 recorded -> wake
write_jsonl(transcript_full, make_batch_rows(now_iso) + [
    {"type": "USER_INPUT", "content": "<USER_REQUEST>\n" + notice("t-1") + "\n</USER_REQUEST>"},
])
assert invoke_raw({
    "hookEventName": "PreInvocation",
    "invocationNum": 0,
    "transcriptPath": str(transcript),
    "lastUserInput": f"<USER_REQUEST>\n{notice('t-2')}\n\n{notice('t-3')}\n</USER_REQUEST>",
}) == {}
# Immediate wake conditions: failed, cancelled, race, 1/1, human prompt, invocationNum > 0
for wake_input, inv in [
    (notice("t-2", status="failed"), 0),
    (notice("t-2", status="cancelled"), 0),
    (notice("t-2", title="[race] arm 2"), 0),
    ("Please continue with step 2", 0),
    (notice("t-2"), 1),
]:
    assert invoke_raw({
        "hookEventName": "PreInvocation",
        "invocationNum": inv,
        "transcriptPath": str(transcript),
        "lastUserInput": f"<USER_REQUEST>\n{wake_input}\n</USER_REQUEST>",
    }) == {}, (wake_input, inv)
# Opt-outs
assert invoke_raw({
    "hookEventName": "PreInvocation",
    "invocationNum": 0,
    "transcriptPath": str(transcript),
    "lastUserInput": f"<USER_REQUEST>\n{notice('t-2')}\n</USER_REQUEST>",
}, env={"AGY_DELEGATE_BARRIER": "0"}) == {}
assert invoke_raw({
    "hookEventName": "PreInvocation",
    "invocationNum": 0,
    "transcriptPath": str(transcript),
    "lastUserInput": f"<USER_REQUEST>\n{notice('t-2')}\n</USER_REQUEST>",
}, env={"AGENT_HOOKS_OBSERVE_ONLY": "1"}) == {}
# Race batch skipped even when notification title lacks tag
write_jsonl(transcript_full, make_batch_rows(now_iso, titles=("[race] A", "B")))
assert invoke_raw({
    "hookEventName": "PreInvocation",
    "invocationNum": 0,
    "transcriptPath": str(transcript),
    "lastUserInput": f"<USER_REQUEST>\n{notice('t-2', title='B')}\n</USER_REQUEST>",
}) == {}
# Single-task 1/1 batch wakes
write_jsonl(transcript_full, make_batch_rows(now_iso, titles=("solo",)))
assert invoke_raw({
    "hookEventName": "PreInvocation",
    "invocationNum": 0,
    "transcriptPath": str(transcript),
    "lastUserInput": f"<USER_REQUEST>\n{notice('t-1', title='solo')}\n</USER_REQUEST>",
}) == {}
# Expired TTL > 15m fails open
write_jsonl(transcript_full, make_batch_rows(old_iso))
assert invoke_raw({
    "hookEventName": "PreInvocation",
    "invocationNum": 0,
    "transcriptPath": str(transcript),
    "lastUserInput": f"<USER_REQUEST>\n{notice('t-1')}\n</USER_REQUEST>",
}) == {}
# task_cancel shrinks batch to complete
write_jsonl(transcript_full, make_batch_rows(now_iso, titles=("A", "B")) + [{
    "type": "PLANNER_RESPONSE",
    "tool_calls": [{
        "name": "mcp_t3-code_tool_call",
        "args": {"name": "task_cancel", "arguments": {"taskId": "t-2"}},
    }],
}])
assert invoke_raw({
    "hookEventName": "PreInvocation",
    "invocationNum": 0,
    "transcriptPath": str(transcript),
    "lastUserInput": f"<USER_REQUEST>\n{notice('t-1')}\n</USER_REQUEST>",
}) == {}


def read(**args):
    event = dict(hookEventName="PreToolUse", conversationId="native", cwd=os.getcwd(),
                 toolCall=dict(name="read_file", args=dict(Path="example.py", **args)))
    return json.loads(subprocess.check_output(pre, input=json.dumps(event), text=True))


assert read() == {} and read(StartLine=1, EndLine=2) == {}
assert "reason" in read() and read()["decision"] == "deny"


def post(text, command="build"):
    event = dict(hookEventName="PostToolUse", result=text,
                 toolCall=dict(name="run_command", args=dict(CommandLine=command)))
    return invoke_raw(event)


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
    assert post(summary) == {}
    assert post(logs + "\nINFO " + summary.splitlines()[-1]) == {}
    for cmd in ("rg --json x", "rtk bypass build", "headroom_retrieve " + key,
                "rtk git status", "env rtk test", "git diff", "git show HEAD"):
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


def delegation(name):
    args = {"task": "Inspect the fixture."}
    if name in ("mcp_t3-code_tool_call", "tool_call"):
        args = json.dumps({"name": "delegate_task", "arguments": args})
    elif name == "mcp_tool":
        args = {"toolName": "delegate_task", "arguments": json.dumps(args)}
    elif name == "call_mcp_tool":
        args = {"ServerName": "t3-code", "ToolName": "delegate_task", "Arguments": json.dumps(args)}
    return dict(conversationId=name, toolCall=dict(name=name, id="call-1", args=args))


completed = json.dumps({"structuredContent": {"taskId": "child", "status": "completed"}})
stop = dict(hookEventName="Stop", fullyIdle=True, terminationReason="NO_TOOL_CALL")


if os.environ.get("realHarness"):
    prompt = dict(hookEventName="PreInvocation", conversationId="guide", invocationNum=1)
    assert invoke("harness play guide t3-async", "guide") == {}
    assert invoke_raw(prompt)["injectSteps"]
    assert invoke_raw(prompt) == {}

    for name in dispatch_tools:
        event = delegation(name)
        session = event["conversationId"]
        assert invoke_raw(dict(hookEventName="PreInvocation", conversationId=session, invocationNum=0,
                               lastUserInput="/orchestrator /grill-me"))["injectSteps"]
        assert invoke_raw(dict(hookEventName="PreToolUse", **event))["decision"] == "deny"
        assert invoke_raw(dict(hookEventName="PostToolUse", **event, result=json.dumps({"taskId": "child"}))) == {}
        waiting = invoke_raw(dict(stop, conversationId=session))
        assert waiting == {}, (name, waiting)
        assert invoke_raw(dict(hookEventName="PostToolUse", **event, result=completed)) == {}
        decision = invoke_raw(dict(stop, conversationId=session))
        assert decision["decision"] == "continue" and decision["reason"], decision

    assert invoke_raw({
        "hookEventName": "PreToolUse",
        "conversationId": "orch-1",
        "toolCall": {"name": "write_file", "args": {"Path": "example.py"}},
    }, env={"AGENT_ROLE": "orchestrator"})["decision"] == "deny"
    assert invoke_raw({
        "hookEventName": "PreToolUse",
        "conversationId": "orch-1",
        "toolCall": {"name": "read_file", "args": {"Path": "example.py"}},
    }, env={"AGENT_ROLE": "orchestrator"})["decision"] == "deny"
    assert invoke_raw({
        "hookEventName": "PreToolUse",
        "conversationId": "orch-1",
        "toolCall": {"name": "read_file", "args": {"Path": "example.py", "StartLine": 1, "EndLine": 10}},
    }, env={"AGENT_ROLE": "orchestrator"})["decision"] == "deny"
    assert invoke_raw({"hookEventName": "PreInvocation", "conversationId": "latched",
                       "lastUserInput": "[role:orchestrator]"})["injectSteps"]
    assert "deny" in invoke("pwd", "latched")
    assert invoke_raw({"hookEventName": "PreInvocation", "conversationId": "latched",
                       "lastUserInput": "[role:default]"}) == {}
    assert invoke("pwd", "latched") == {}
    assert invoke_raw({
        "hookEventName": "PreToolUse",
        "conversationId": "worker-1",
        "toolCall": {"name": "write_file", "args": {"Path": "example.py"}},
    }) == {}

    assert invoke_raw({
        "hookEventName": "PreToolUse", "conversationId": "arena-agy-1",
        "toolCall": {"name": "run_command", "args": {"CommandLine": "true"}},
    }, env={"HARNESS_ARENA_CARD": "A"}) == {}
    deck_res = invoke_raw({
        "hookEventName": "PreInvocation", "conversationId": "arena-agy-1",
        "lastUserInput": "Compare options.",
    }, env={"HARNESS_ARENA_CARD": "A"})
    body = deck_res["injectSteps"][0]["systemMessage"]["systemMessage"]
    assert "A Minimalist" in body and "principle-laziness-protocol" in body, deck_res

else:
    forwarded = []
    for name in dispatch_tools:
        event = dict(hookEventName="PostToolUse", **delegation(name), result=completed)
        assert invoke_raw(event) == {}
        forwarded.append(event)
    assert invoke_raw(stop) == {"decision": "continue", "reason": "fixture"}
    lifecycle = (Path.home() / "lifecycle.jsonl").read_text().splitlines()
    assert [json.loads(line) for line in lifecycle] == [*forwarded, stop]
    assert invoke_raw({
        "hookEventName": "PreToolUse", "conversationId": "fixture",
        "toolCall": {"name": "write_file", "args": {"Path": "example.py"}},
    }) == {"decision": "deny", "reason": "fixture"}
    result = invoke_raw({"hookEventName": "PreInvocation", "conversationId": "fixture",
                         "lastUserInput": "fixture"})
    assert result["injectSteps"][0]["systemMessage"]["systemMessage"] == "fixture"

events_file = Path(os.environ["XDG_CACHE_HOME"]) / "agent-hooks" / "events.jsonl"
events = [json.loads(line) for line in events_file.read_text(encoding="utf-8").splitlines()]
hooks_seen = {e.get("hook") for e in events}
assert {"dispatch", "headroom_ccr"} <= hooks_seen, hooks_seen
if os.environ.get("realHarness"):
    assert {"orchestrator_guard", "deck_inject"} <= hooks_seen, hooks_seen
