"""Translate native ACP hooks without forwarding provider requests or credentials."""
import http.client
import json
import re
import shlex
import subprocess
import sys


def request(path, body=None):
    conn = http.client.HTTPConnection("127.0.0.1", int(sys.argv[1]), timeout=4 if body else 1)
    try:
        conn.request("GET" if body is None else "POST", "/v1/" + path,
                     None if body is None else json.dumps(body), {"Content-Type": "application/json"})
        response = conn.getresponse()
        if response.status != 200:
            raise ValueError(response.status)
        return json.load(response)
    finally:
        conn.close()


def retrieve(key):
    if not re.fullmatch("[0-9a-f]{12,64}", key):
        raise ValueError("expected a Headroom hash")
    return request("retrieve/" + key)["original_content"]


def compress(event, command):
    text = event.get("result", "")
    if event.get("error") or not 4096 <= len(text) <= 1_000_000:
        return {}
    # ACP includes command metadata in the result. Keep it outside the CCR store.
    header = re.match(
        r"(?:Created At: [^\r\n]+\r?\nCompleted At: [^\r\n]+\r?\n)?"
        r"Command exited with code 0\.\r?\n\r?\nCommand output:\r?\n", text)
    prefix = header[0] if header else ""
    text = text[len(prefix):]
    # Only homogeneous log streams. Never resummarize recovery or machine output.
    if "headroom_retrieve" in command or "rtk bypass" in command:
        return {}
    if not all(re.match(r"^(?:\d{4}-\d\d-\d\d[ T:0-9.,Z+-]*\s+)?\[?(?:INFO|DEBUG|WARN|ERROR|TRACE)\b", line)
               for line in text.splitlines()):
        return {}
    if subprocess.check_output([sys.argv[3]], input=command, text=True, timeout=1).strip():
        return {}
    compressed = request("compress", {
        "model": "gpt-4o",  # Local tokenizer selection only. No completion request.
        "messages": [{"role": "tool", "tool_call_id": "log", "content": text}],
        "config": {"mode": "ccr"},
    })["messages"][0]["content"]
    marker = re.search(r"hash=([0-9a-f]+)", compressed)
    if marker and len(compressed) < len(text) and retrieve(marker[1]) == text:
        return {"overwriteResult": prefix + compressed}
    return {}


def hook(event):
    call = event["toolCall"]
    args = call["args"]
    if call["name"] == "read_file":
        if event["hookEventName"] != "PreToolUse" or any(k in args for k in ("StartLine", "EndLine", "ByteOffset")):
            return {}
        command = "cat -- " + shlex.quote(args["Path"])
    elif call["name"] == "run_command":
        command = args["CommandLine"]
    else:
        return {}
    if event["hookEventName"] == "PostToolUse":
        try:
            return compress(event, command)
        except Exception:
            return {}
    if event["hookEventName"] != "PreToolUse":
        return {}
    session = event.get("conversationId", "")
    payload = dict(hook_event_name="PreToolUse", tool_name="Bash", tool_input={"command": command},
                   cwd=event.get("cwd") or "", session_id="agy-" + session if session else "",
                   tool_use_id=call.get("id", ""), transcript_path=event.get("transcriptPath", ""),
                   permission_mode="default", model=event.get("modelName", ""))
    raw = subprocess.check_output([sys.argv[2]], input=json.dumps(payload), text=True, timeout=4)
    result = json.loads(raw or "{}").get("hookSpecificOutput", {})
    if result.get("permissionDecision") == "deny":
        return {"decision": "deny", "reason": result["permissionDecisionReason"]}
    if "additionalContext" in result:
        return {"reason": result["additionalContext"]}
    if call["name"] == "run_command" and "updatedInput" in result:
        return {"overwrite": {"CommandLine": result["updatedInput"]["command"]}}
    return {}


if sys.argv[2] == "retrieve":
    sys.stdout.write(retrieve(sys.argv[3]))
else:
    print(json.dumps(hook(json.load(sys.stdin))))
