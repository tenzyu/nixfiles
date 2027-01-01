from datetime import datetime, timezone
import http.client
import json
import os
from pathlib import Path
import re
import shlex
import subprocess
import sys
import tempfile
import time
from urllib.parse import urlsplit

PLAN_ECHO_THRESHOLD = 1500
BATCH_BARRIER_TTL_SECONDS = 900
DELEGATE_NOTICE_RE = re.compile(
    r"Delegated task (?P<task_id>\S+)(?: \((?P<title>[^\n]*)\))?"
    r"(?: in child thread (?P<child>\S+))? "
    r"\[(?P<status>completed|failed|cancelled|interrupted)\](?P<delim>:\r?\n|\.)"
)
RACE_TITLE_RE = re.compile(r"(?i)\[race\]|first[- ]pass")
WRAPPER_TAG_RE = re.compile(
    r"<(?:t3_code_instructions|runtime_info|ADDITIONAL_METADATA)>.*?</(?:t3_code_instructions|runtime_info|ADDITIONAL_METADATA)>|</?USER_REQUEST>",
    re.S,
)
TERMINAL_STATUSES = frozenset({"completed", "failed", "cancelled", "interrupted"})


def audit(record):
    try:
        cache_home = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache"))
        audit_dir = cache_home / "agent-hooks"
        audit_dir.mkdir(parents=True, exist_ok=True)
        os.chmod(audit_dir, 0o700)
        entry = {
            "time": time.time(),
            "observe": os.environ.get("AGENT_HOOKS_OBSERVE_ONLY") == "1",
            **record,
        }
        with (audit_dir / "audit.jsonl").open("a", encoding="utf-8") as fh:
            fh.write(json.dumps(entry) + "\n")
    except Exception:
        pass


def parse_iso(value):
    if not isinstance(value, str) or not value:
        return None
    try:
        dt = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
    return dt if dt.tzinfo is not None else dt.replace(tzinfo=timezone.utc)


def load_post_checkpoint(transcript_path):
    if not isinstance(transcript_path, str) or not transcript_path:
        return []
    path = Path(transcript_path)
    full_path = path.with_name("transcript_full.jsonl")
    target = full_path if full_path.is_file() else path
    if not target.is_file():
        return []
    rows = []
    try:
        with target.open(encoding="utf-8", errors="replace") as fh:
            for line in fh:
                line = line.strip()
                if not line:
                    continue
                try:
                    row = json.loads(line)
                except ValueError:
                    continue
                if isinstance(row, dict):
                    rows.append(row)
    except OSError:
        return []
    last_checkpoint = -1
    for idx, row in enumerate(rows):
        if row.get("type") == "CHECKPOINT":
            last_checkpoint = idx
    return rows[last_checkpoint + 1 :]


def parse_tool_args(raw):
    if isinstance(raw, dict):
        return raw
    if isinstance(raw, str):
        try:
            parsed = json.loads(raw)
        except ValueError:
            return {}
        return parsed if isinstance(parsed, dict) else {}
    return {}


def parse_nested_mcp_call(tc):
    name = tc.get("name", "")
    args = parse_tool_args(tc.get("args", tc.get("arguments")))
    if name == "mcp_t3-code_tool_call":
        inner_name = args.get("name") or args.get("toolName") or ""
        inner_args = parse_tool_args(args.get("arguments", args.get("input")))
        return inner_name, inner_args
    if name == "mcp_tool":
        inner_name = args.get("toolName") or args.get("name") or ""
        inner_args = parse_tool_args(args.get("arguments", args.get("input")))
        if not inner_args and "taskId" in args:
            inner_args = args
        return inner_name, inner_args
    return name, args


def handle_exit_plan_mode(event, args):
    plan = args.get("plan")
    if not isinstance(plan, str):
        return {}
    plan_bytes = len(plan.encode("utf-8"))
    if plan_bytes < PLAN_ECHO_THRESHOLD:
        return {}
    artifact_dir = event.get("artifactDirectoryPath")
    if not isinstance(artifact_dir, str) or not artifact_dir:
        return {}
    observe = os.environ.get("AGENT_HOOKS_OBSERVE_ONLY") == "1"
    step_idx = event.get("stepIdx", "latest")
    backup = Path(artifact_dir) / "scratch" / f"plan-{step_idx}.md"
    if observe:
        audit({
            "hook": "exit_plan_mode",
            "decision": "overwrite",
            "bytes": plan_bytes,
            "backup": str(backup),
        })
        return {}
    try:
        scratch_dir = backup.parent
        scratch_dir.mkdir(parents=True, exist_ok=True)
        os.chmod(scratch_dir, 0o700)
        fd, tmp_name = tempfile.mkstemp(dir=scratch_dir, prefix=".plan-", suffix=".tmp")
        try:
            os.fchmod(fd, 0o600)
            with os.fdopen(fd, "w", encoding="utf-8") as fh:
                fh.write(plan)
            os.replace(tmp_name, backup)
        except Exception:
            Path(tmp_name).unlink(missing_ok=True)
            raise
    except Exception:
        return {}
    audit({
        "hook": "exit_plan_mode",
        "decision": "overwrite",
        "bytes": plan_bytes,
        "backup": str(backup),
    })
    return {
        "overwrite": {
            "plan": (
                "Execute the plan emitted in the immediately preceding exit_plan_mode "
                f"tool call verbatim (echo deduplicated to save context; backup: {backup})."
            )
        }
    }


def extract_task_status_id(call):
    name = call.get("name", "")
    args = parse_tool_args(call.get("args"))
    if name == "mcp_t3-code_task_status":
        tid = args.get("taskId")
        return tid if isinstance(tid, str) and tid else None
    if name == "mcp_tool":
        inner_name = args.get("toolName") or args.get("name")
        if inner_name in ("task_status", "mcp_t3-code_task_status"):
            nested = parse_tool_args(args.get("arguments", args.get("input")))
            tid = nested.get("taskId") if nested else args.get("taskId")
            return tid if isinstance(tid, str) and tid else None
    return None


def task_already_inlined(rows, task_id):
    inlined = False
    child_thread = None
    for row in rows:
        rtype = row.get("type")
        if rtype == "USER_INPUT":
            content = row.get("content") or ""
            for m in DELEGATE_NOTICE_RE.finditer(content):
                if m.group("task_id") == task_id:
                    child_thread = m.group("child")
                    inlined = m.group("delim").startswith(":")
        elif rtype == "PLANNER_RESPONSE":
            for tc in row.get("tool_calls") or []:
                inner_name, inner_args = parse_nested_mcp_call(tc)
                serialized = json.dumps(inner_args)
                if inner_name == "t3_thread_send":
                    if (child_thread and child_thread in serialized) or task_id in serialized:
                        inlined = False
                elif inner_name in ("delegate_task", "mcp_t3-code_delegate_task"):
                    if task_id in serialized:
                        inlined = False
    return inlined


def handle_task_status(event, call):
    task_id = extract_task_status_id(call)
    if not task_id:
        return {}
    rows = load_post_checkpoint(event.get("transcriptPath"))
    if not task_already_inlined(rows, task_id):
        return {}
    observe = os.environ.get("AGENT_HOOKS_OBSERVE_ONLY") == "1"
    audit({"hook": "task_status", "decision": "deny", "task_id": task_id})
    if observe:
        return {}
    return {
        "decision": "deny",
        "reason": (
            f"Result for {task_id} was already delivered inline in the completion "
            "notification above and marked delivered by T3. Reuse that notification "
            "text instead of calling task_status; if sibling delegates are still "
            "running, end your turn without tool calls."
        ),
    }


def extract_json_object(text):
    start = text.find("{")
    if start == -1:
        return None
    try:
        obj, _ = json.JSONDecoder().raw_decode(text[start:])
    except ValueError:
        return None
    return obj if isinstance(obj, dict) else None


def handle_pre_invocation(event):
    if event.get("invocationNum") != 0:
        return {}
    last_input = WRAPPER_TAG_RE.sub("", event.get("lastUserInput") or "").strip()
    if not last_input.startswith("Delegated task ") or DELEGATE_NOTICE_RE.match(last_input) is None:
        return {}
    matches = list(DELEGATE_NOTICE_RE.finditer(last_input))
    if not matches:
        return {}
    for m in matches:
        if m.group("status") != "completed":
            return {}
        if RACE_TITLE_RE.search(m.group("title") or ""):
            return {}
    rows = load_post_checkpoint(event.get("transcriptPath"))
    batches = []
    arrived_ids = {m.group("task_id") for m in matches}
    pending_tcs = []
    tc_cursor = 0
    current_pr_time = None
    current_batch_ids = []
    current_batch_race = False

    def flush_batch():
        nonlocal current_batch_ids, current_batch_race
        if not current_batch_race and len(current_batch_ids) >= 2:
            batches.append({"ids": set(current_batch_ids), "created_at": current_pr_time})
        current_batch_ids = []
        current_batch_race = False

    for row in rows:
        rtype = row.get("type")
        if rtype == "USER_INPUT":
            flush_batch()
            pending_tcs = []
            tc_cursor = 0
            for m in DELEGATE_NOTICE_RE.finditer(row.get("content") or ""):
                arrived_ids.add(m.group("task_id"))
        elif rtype == "PLANNER_RESPONSE":
            flush_batch()
            pending_tcs = row.get("tool_calls") or []
            tc_cursor = 0
            current_pr_time = parse_iso(row.get("created_at"))
            for tc in pending_tcs:
                inner_name, inner_args = parse_nested_mcp_call(tc)
                if inner_name in ("task_cancel", "mcp_t3-code_task_cancel"):
                    cancelled_id = inner_args.get("taskId")
                    if isinstance(cancelled_id, str) and cancelled_id:
                        for batch in batches:
                            batch["ids"].discard(cancelled_id)
        elif rtype == "GENERIC":
            if tc_cursor >= len(pending_tcs):
                continue
            tc = pending_tcs[tc_cursor]
            tc_cursor += 1
            tc_name, tc_args = parse_nested_mcp_call(tc)
            if tc_name not in ("delegate_task", "mcp_t3-code_delegate_task"):
                continue
            if tc_args.get("mode") == "wait":
                continue
            title = tc_args.get("title") or ""
            if RACE_TITLE_RE.search(title):
                current_batch_race = True
                continue
            obj = extract_json_object(row.get("content") or "")
            if not obj:
                continue
            tid = obj.get("taskId")
            if not isinstance(tid, str) or not tid:
                continue
            if obj.get("status") in TERMINAL_STATUSES:
                continue
            if RACE_TITLE_RE.search(obj.get("link") or "") or RACE_TITLE_RE.search(obj.get("title") or ""):
                current_batch_race = True
                continue
            current_batch_ids.append(tid)
    flush_batch()

    matched_ids = {m.group("task_id") for m in matches}
    target_batch = None
    for batch in reversed(batches):
        if batch["ids"] & matched_ids:
            target_batch = batch
            break
    if target_batch is None:
        return {}
    created_at = target_batch["created_at"]
    if created_at is not None and (datetime.now(timezone.utc) - created_at).total_seconds() > BATCH_BARRIER_TTL_SECONDS:
        return {}
    remaining = target_batch["ids"] - arrived_ids
    if not remaining:
        return {}
    total = len(target_batch["ids"])
    arrived = total - len(remaining)
    observe = os.environ.get("AGENT_HOOKS_OBSERVE_ONLY") == "1"
    barrier_off = os.environ.get("AGY_DELEGATE_BARRIER") == "0"
    audit({
        "hook": "delegate_barrier",
        "decision": "terminate",
        "arrived": arrived,
        "total": total,
        "disabled": barrier_off,
    })
    if observe or barrier_off:
        return {}
    return {"terminationBehavior": "terminate"}


def request(path, body=None):
    endpoint = urlsplit(sys.argv[1])
    conn = http.client.HTTPConnection(endpoint.hostname, endpoint.port, timeout=4 if body else 1)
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


def emit_telemetry(payload):
    if len(sys.argv) <= 5:
        return
    try:
        subprocess.run(
            [sys.executable, "-I", sys.argv[5]],
            input=json.dumps(payload),
            text=True,
            timeout=1,
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            check=False,
        )
    except Exception:
        pass


def harness(event, only):
    if sys.argv[4] == "":
        return {}
    try:
        raw = subprocess.check_output(
            [sys.argv[4], "guard", "hook", "--format", "antigravity", "--only", only],
            input=json.dumps(event), text=True, timeout=2,
        )
        return json.loads(raw) if raw.strip() else {}
    except (OSError, subprocess.SubprocessError, ValueError):
        return {"decision": "deny", "reason": "Harness unavailable. Check harness release status or run harness release init CHECKOUT."}


def compress(event, command):
    text = event.get("result", "")
    raw_bytes = len(text.encode("utf-8"))
    if event.get("error") or not 4096 <= len(text) <= 1_000_000:
        emit_telemetry({
            "hook": "post_tool",
            "client": "antigravity",
            "session_id": "agy-" + (event.get("conversationId") or ""),
            "tool_name": "run_command",
            "tool_input": {"command": command},
            "decision": "pass",
            "raw_bytes": raw_bytes,
            "compressed_bytes": raw_bytes,
        })
        return {}
    # ACP includes command metadata in the result. Keep it outside the CCR store.
    header = re.match(
        r"(?:Created At: [^\r\n]+\r?\nCompleted At: [^\r\n]+\r?\n)?"
        r"Command exited with code 0\.\r?\n\r?\nCommand output:\r?\n", text)
    prefix = header[0] if header else ""
    text = text[len(prefix):]
    if (len(text) < 4096 or "headroom_retrieve" in command or "hash=" in text
            or "<<ccr:" in text or re.search(r"\brtk\b|diff-blast|cce-search|graphify-search", command)):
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
    markers = re.findall(r"(?:Retrieve (?:more|original): hash=|<<ccr:)([a-f0-9]{12,24})\b", compressed)
    if len(markers) == 1 and len(compressed) < len(text) and retrieve(markers[0]) == text:
        out_text = prefix + compressed
        emit_telemetry({
            "hook": "headroom_ccr",
            "client": "antigravity",
            "session_id": "agy-" + (event.get("conversationId") or ""),
            "tool_name": "run_command",
            "tool_input": {"command": command},
            "decision": "overwrite",
            "raw_bytes": raw_bytes,
            "compressed_bytes": len(out_text.encode("utf-8")),
        })
        return {"overwriteResult": out_text}
    return {}


def hook(event):
    event_name = event.get("hookEventName")
    if event_name == "PreInvocation":
        try:
            barrier = handle_pre_invocation(event)
        except Exception:
            barrier = {}
        return barrier or harness(event, "play")
    call = event.get("toolCall") or {}
    call_name = call.get("name", "")
    args = parse_tool_args(call.get("args"))
    context = {}
    if event_name == "PreToolUse":
        context = harness(event, "guard")
        if context.get("decision") == "deny":
            return context
        if call_name == "exit_plan_mode":
            try:
                return handle_exit_plan_mode(event, args)
            except Exception:
                return {}
        if call_name in ("mcp_t3-code_task_status", "mcp_tool"):
            try:
                return handle_task_status(event, call)
            except Exception:
                return {}
        if call_name in ("write_file", "edit_file"):
            return {}
    if call_name == "read_file":
        if event_name != "PreToolUse" or any(k in args for k in ("StartLine", "EndLine", "ByteOffset")):
            return context
        command = "cat -- " + shlex.quote(args["Path"])
    elif call_name == "run_command":
        command = args["CommandLine"]
    else:
        return context
    if event_name == "PostToolUse":
        try:
            return compress(event, command)
        except Exception:
            return {}
    if event_name != "PreToolUse":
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
    if context:
        return context
    if "additionalContext" in result:
        return {"reason": result["additionalContext"]}
    if call_name == "run_command" and "updatedInput" in result:
        return {"overwrite": {"CommandLine": result["updatedInput"]["command"]}}
    return {}


if sys.argv[2] == "retrieve":
    sys.stdout.write(retrieve(sys.argv[3]))
else:
    print(json.dumps(hook(json.load(sys.stdin))))
