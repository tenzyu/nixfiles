import json
import os
import runpy
import subprocess
import sys


def invoke(cmd, session="fixture", hook="pipeline"):
    payload = dict(session_id=session, cwd=os.getcwd(), hook_event_name="PreToolUse",
                   tool_name="Bash", tool_use_id="call", permission_mode="default",
                   transcript_path="/fixture/transcript.jsonl", model="fixture",
                   tool_input={"command": cmd})
    raw = subprocess.check_output([os.environ[hook]], text=True, timeout=5, input=json.dumps(payload))
    if not raw.strip():
        return {}
    result = json.loads(raw)["hookSpecificOutput"]
    assert result["hookEventName"] == "PreToolUse"
    if result.get("permissionDecision") == "deny":
        return {"deny": result["permissionDecisionReason"]}
    if "updatedInput" in result:
        return {"rewrite": result["updatedInput"]["command"]}
    assert set(result) == {"hookEventName", "additionalContext"}
    return {"advice": result["additionalContext"]}


checks = runpy.run_path(sys.argv[1])
checks["check_guard"](lambda cmd: invoke(cmd, hook="noHarness"))
assert invoke("git status", hook="noHarness") == {"rewrite": "rtk git status"}
assert not invoke("git diff", hook="noHarness")
checks["check_guard"](lambda cmd: invoke(cmd, hook="noRtk"))
assert not invoke("git status", hook="noRtk")
assert "deny" in invoke("git add -A", hook="noRtk")
checks["check_pipeline"](invoke, "fixture.json")
