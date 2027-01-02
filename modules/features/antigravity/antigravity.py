from __future__ import annotations

from collections.abc import Sequence
from dataclasses import dataclass, field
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
from typing import Any, Literal
from urllib.parse import urlsplit

_TELEMETRY_DIR = Path(__file__).parent
if not (_TELEMETRY_DIR / "telemetry.py").is_file():
    _TELEMETRY_DIR = Path(__file__).resolve().parent.parent / "agent-harness"
if str(_TELEMETRY_DIR) not in sys.path:
    sys.path.insert(0, str(_TELEMETRY_DIR))

import telemetry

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
DELEGATE_TOOLS = frozenset({"delegate_task", "mcp_t3-code_delegate_task"})
TASK_STATUS_TOOLS = frozenset({"task_status", "mcp_t3-code_task_status"})
TASK_CANCEL_TOOLS = frozenset({"task_cancel", "mcp_t3-code_task_cancel"})

HarnessScope = Literal["play", "guard", "all"]


@dataclass(frozen=True)
class HookConfig:
    endpoint: str
    dispatcher: str = ""
    command_policy: str = ""
    guard: str = ""


@dataclass(frozen=True)
class ToolCall:
    name: str
    args: dict[str, Any]
    id: str = ""
    inner_name: str = ""
    inner_args: dict[str, Any] = field(default_factory=dict)

    @classmethod
    def parse(cls, raw: Any) -> ToolCall:
        if not isinstance(raw, dict):
            return cls(name="", args={})
        name = _as_str(raw.get("name"))
        args = parse_tool_args(raw.get("args", raw.get("arguments")))
        inner_name, inner_args = unwrap_nested_mcp_call(name, args)
        return cls(
            name=name,
            args=args,
            id=_as_str(raw.get("id")),
            inner_name=inner_name,
            inner_args=inner_args,
        )


@dataclass(frozen=True)
class PreInvocationEvent:
    invocation_num: int | None
    last_user_input: str
    transcript_path: str
    raw: dict[str, Any]
    hook_event_name: Literal["PreInvocation"] = "PreInvocation"


@dataclass(frozen=True)
class StopEvent:
    raw: dict[str, Any]
    hook_event_name: Literal["Stop"] = "Stop"


@dataclass(frozen=True)
class PostToolUseEvent:
    tool_call: ToolCall
    result: str
    error: bool
    conversation_id: str
    raw: dict[str, Any]
    hook_event_name: Literal["PostToolUse"] = "PostToolUse"


@dataclass(frozen=True)
class PreToolUseEvent:
    tool_call: ToolCall
    cwd: str
    conversation_id: str
    transcript_path: str
    artifact_directory_path: str
    step_idx: int | str
    model_name: str
    raw: dict[str, Any]
    hook_event_name: Literal["PreToolUse"] = "PreToolUse"


@dataclass(frozen=True)
class UnknownEvent:
    hook_event_name: str
    raw: dict[str, Any]


HookEvent = (
    PreInvocationEvent
    | StopEvent
    | PostToolUseEvent
    | PreToolUseEvent
    | UnknownEvent
)


@dataclass(frozen=True)
class AllowDecision:
    kind: Literal["allow"] = "allow"

    def to_dict(self) -> dict[str, Any]:
        return {}


@dataclass(frozen=True)
class DenyDecision:
    reason: str
    kind: Literal["deny"] = "deny"

    def to_dict(self) -> dict[str, Any]:
        return {"decision": "deny", "reason": self.reason}


@dataclass(frozen=True)
class AdviseDecision:
    reason: str
    kind: Literal["advise"] = "advise"

    def to_dict(self) -> dict[str, Any]:
        return {"reason": self.reason}


@dataclass(frozen=True)
class OverwriteArgsDecision:
    overwrite: dict[str, Any]
    kind: Literal["overwrite_args"] = "overwrite_args"

    def to_dict(self) -> dict[str, Any]:
        return {"overwrite": self.overwrite}


@dataclass(frozen=True)
class OverwriteResultDecision:
    result: str
    kind: Literal["overwrite_result"] = "overwrite_result"

    def to_dict(self) -> dict[str, Any]:
        return {"overwriteResult": self.result}


@dataclass(frozen=True)
class TerminateDecision:
    kind: Literal["terminate"] = "terminate"

    def to_dict(self) -> dict[str, Any]:
        return {"terminationBehavior": "terminate"}


@dataclass(frozen=True)
class PassthroughDecision:
    payload: dict[str, Any]
    kind: Literal["passthrough"] = "passthrough"

    def to_dict(self) -> dict[str, Any]:
        return self.payload


HookDecision = (
    AllowDecision
    | DenyDecision
    | AdviseDecision
    | OverwriteArgsDecision
    | OverwriteResultDecision
    | TerminateDecision
    | PassthroughDecision
)

ALLOW = AllowDecision()


@dataclass
class DelegateBatch:
    ids: set[str]
    created_at: datetime | None


def _as_str(value: Any, default: str = "") -> str:
    return value if isinstance(value, str) else default


def parse_tool_args(raw: Any) -> dict[str, Any]:
    if isinstance(raw, dict):
        return raw
    if isinstance(raw, str):
        try:
            parsed = json.loads(raw)
        except ValueError:
            return {}
        return parsed if isinstance(parsed, dict) else {}
    return {}


def unwrap_nested_mcp_call(name: str, args: dict[str, Any]) -> tuple[str, dict[str, Any]]:
    if name in ("mcp_t3-code_tool_call", "tool_call", "mcp_tool"):
        primary, alternate = ("toolName", "name") if name == "mcp_tool" else ("name", "toolName")
        inner_name = _as_str(args.get(primary) or args.get(alternate))
        inner_args = parse_tool_args(args.get("arguments", args.get("input")))
        if not inner_args and "taskId" in args:
            inner_args = args
        return inner_name, inner_args
    return name, args


def parse_hook_event(raw: Any) -> HookEvent:
    if not isinstance(raw, dict):
        return UnknownEvent(hook_event_name="", raw={})
    event_name = _as_str(raw.get("hookEventName"))
    if event_name == "PreInvocation":
        inv = raw.get("invocationNum")
        invocation_num = inv if isinstance(inv, int) and not isinstance(inv, bool) else None
        return PreInvocationEvent(
            invocation_num=invocation_num,
            last_user_input=_as_str(raw.get("lastUserInput")),
            transcript_path=_as_str(raw.get("transcriptPath")),
            raw=raw,
        )
    if event_name == "Stop":
        return StopEvent(raw=raw)
    if event_name == "PostToolUse":
        return PostToolUseEvent(
            tool_call=ToolCall.parse(raw.get("toolCall")),
            result=_as_str(raw.get("result")),
            error=bool(raw.get("error")),
            conversation_id=_as_str(raw.get("conversationId")),
            raw=raw,
        )
    if event_name == "PreToolUse":
        step_raw = raw.get("stepIdx", "latest")
        step_idx: int | str = step_raw if isinstance(step_raw, (int, str)) and not isinstance(step_raw, bool) else "latest"
        return PreToolUseEvent(
            tool_call=ToolCall.parse(raw.get("toolCall")),
            cwd=_as_str(raw.get("cwd")),
            conversation_id=_as_str(raw.get("conversationId")),
            transcript_path=_as_str(raw.get("transcriptPath")),
            artifact_directory_path=_as_str(raw.get("artifactDirectoryPath")),
            step_idx=step_idx,
            model_name=_as_str(raw.get("modelName")),
            raw=raw,
        )
    return UnknownEvent(hook_event_name=event_name, raw=raw)


def parse_harness_decision(response: dict[str, Any]) -> HookDecision:
    if not response:
        return ALLOW
    if response.get("decision") == "deny":
        return DenyDecision(_as_str(response.get("reason")))
    return PassthroughDecision(response)


def parse_iso(value: Any) -> datetime | None:
    if not isinstance(value, str) or not value:
        return None
    try:
        dt = datetime.fromisoformat(value.replace("Z", "+00:00"))
    except ValueError:
        return None
    return dt if dt.tzinfo is not None else dt.replace(tzinfo=timezone.utc)


def load_post_checkpoint(transcript_path: str) -> list[dict[str, Any]]:
    if not transcript_path:
        return []
    path = Path(transcript_path)
    full_path = path.with_name("transcript_full.jsonl")
    target = full_path if full_path.is_file() else path
    if not target.is_file():
        return []
    rows: list[dict[str, Any]] = []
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


def handle_exit_plan_mode(event: PreToolUseEvent) -> HookDecision:
    plan = event.tool_call.inner_args.get("plan")
    if not isinstance(plan, str):
        return ALLOW
    plan_bytes = len(plan.encode("utf-8"))
    if plan_bytes < PLAN_ECHO_THRESHOLD or not event.artifact_directory_path:
        return ALLOW
    backup = Path(event.artifact_directory_path) / "scratch" / f"plan-{event.step_idx}.md"
    audit_record = {
        "hook": "exit_plan_mode",
        "decision": "overwrite",
        "bytes": plan_bytes,
        "backup": str(backup),
    }
    if telemetry.is_observe_only():
        telemetry.audit(audit_record)
        return ALLOW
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
        return ALLOW
    telemetry.audit(audit_record)
    return OverwriteArgsDecision({
        "plan": (
            "Execute the plan emitted in the immediately preceding exit_plan_mode "
            f"tool call verbatim (echo deduplicated to save context; backup: {backup})."
        )
    })


def task_already_inlined(rows: list[dict[str, Any]], task_id: str) -> bool:
    inlined = False
    child_thread: str | None = None
    for row in rows:
        rtype = row.get("type")
        if rtype == "USER_INPUT":
            for m in DELEGATE_NOTICE_RE.finditer(_as_str(row.get("content"))):
                if m.group("task_id") == task_id:
                    child_thread = m.group("child")
                    inlined = m.group("delim").startswith(":")
        elif rtype == "PLANNER_RESPONSE":
            for raw_tc in row.get("tool_calls") or []:
                tc = ToolCall.parse(raw_tc)
                serialized = json.dumps(tc.inner_args)
                if tc.inner_name == "t3_thread_send":
                    if (child_thread and child_thread in serialized) or task_id in serialized:
                        inlined = False
                elif tc.inner_name in DELEGATE_TOOLS and task_id in serialized:
                    inlined = False
    return inlined


def handle_task_status(event: PreToolUseEvent) -> HookDecision:
    task_id = event.tool_call.inner_args.get("taskId")
    if not isinstance(task_id, str) or not task_id:
        return ALLOW
    rows = load_post_checkpoint(event.transcript_path)
    if not task_already_inlined(rows, task_id):
        return ALLOW
    telemetry.audit({"hook": "task_status", "decision": "deny", "task_id": task_id})
    if telemetry.is_observe_only():
        return ALLOW
    return DenyDecision(
        f"Result for {task_id} was already delivered inline in the completion "
        "notification above and marked delivered by T3. Reuse that notification "
        "text instead of calling task_status; if sibling delegates are still "
        "running, end your turn without tool calls."
    )


def extract_json_object(text: str) -> dict[str, Any] | None:
    start = text.find("{")
    if start == -1:
        return None
    try:
        obj, _ = json.JSONDecoder().raw_decode(text[start:])
    except ValueError:
        return None
    return obj if isinstance(obj, dict) else None


def handle_pre_invocation(event: PreInvocationEvent) -> HookDecision:
    if event.invocation_num != 0:
        return ALLOW
    last_input = WRAPPER_TAG_RE.sub("", event.last_user_input).strip()
    if not last_input.startswith("Delegated task ") or DELEGATE_NOTICE_RE.match(last_input) is None:
        return ALLOW
    matches = list(DELEGATE_NOTICE_RE.finditer(last_input))
    if not matches or any(
        m.group("status") != "completed" or RACE_TITLE_RE.search(m.group("title") or "")
        for m in matches
    ):
        return ALLOW

    rows = load_post_checkpoint(event.transcript_path)
    batches: list[DelegateBatch] = []
    arrived_ids = {m.group("task_id") for m in matches}
    pending_tcs: list[ToolCall] = []
    tc_cursor = 0
    current_pr_time: datetime | None = None
    current_batch_ids: list[str] = []
    current_batch_race = False

    def flush_batch() -> None:
        nonlocal current_batch_ids, current_batch_race
        if not current_batch_race and len(current_batch_ids) >= 2:
            batches.append(DelegateBatch(ids=set(current_batch_ids), created_at=current_pr_time))
        current_batch_ids = []
        current_batch_race = False

    for row in rows:
        rtype = row.get("type")
        if rtype == "USER_INPUT":
            flush_batch()
            pending_tcs = []
            tc_cursor = 0
            for m in DELEGATE_NOTICE_RE.finditer(_as_str(row.get("content"))):
                arrived_ids.add(m.group("task_id"))
        elif rtype == "PLANNER_RESPONSE":
            flush_batch()
            pending_tcs = [ToolCall.parse(raw_tc) for raw_tc in row.get("tool_calls") or []]
            tc_cursor = 0
            current_pr_time = parse_iso(row.get("created_at"))
            for tc in pending_tcs:
                if tc.inner_name in TASK_CANCEL_TOOLS:
                    cancelled_id = tc.inner_args.get("taskId")
                    if isinstance(cancelled_id, str) and cancelled_id:
                        for batch in batches:
                            batch.ids.discard(cancelled_id)
        elif rtype == "GENERIC":
            if tc_cursor >= len(pending_tcs):
                continue
            tc = pending_tcs[tc_cursor]
            tc_cursor += 1
            if tc.inner_name not in DELEGATE_TOOLS or tc.inner_args.get("mode") == "wait":
                continue
            if RACE_TITLE_RE.search(_as_str(tc.inner_args.get("title"))):
                current_batch_race = True
                continue
            obj = extract_json_object(_as_str(row.get("content")))
            if not obj:
                continue
            tid = obj.get("taskId")
            if not isinstance(tid, str) or not tid or obj.get("status") in TERMINAL_STATUSES:
                continue
            if RACE_TITLE_RE.search(_as_str(obj.get("link"))) or RACE_TITLE_RE.search(_as_str(obj.get("title"))):
                current_batch_race = True
                continue
            current_batch_ids.append(tid)
    flush_batch()

    matched_ids = {m.group("task_id") for m in matches}
    target_batch = next((batch for batch in reversed(batches) if batch.ids & matched_ids), None)
    if target_batch is None:
        return ALLOW
    if target_batch.created_at is not None and (
        datetime.now(timezone.utc) - target_batch.created_at
    ).total_seconds() > BATCH_BARRIER_TTL_SECONDS:
        return ALLOW
    remaining = target_batch.ids - arrived_ids
    if not remaining:
        return ALLOW
    total = len(target_batch.ids)
    arrived = total - len(remaining)
    barrier_off = os.environ.get("AGY_DELEGATE_BARRIER") == "0"
    telemetry.audit({
        "hook": "delegate_barrier",
        "decision": "terminate",
        "arrived": arrived,
        "total": total,
        "disabled": barrier_off,
    })
    if telemetry.is_observe_only() or barrier_off:
        return ALLOW
    return TerminateDecision()


def request(endpoint_url: str, path: str, body: dict[str, Any] | None = None) -> dict[str, Any]:
    endpoint = urlsplit(endpoint_url)
    conn = http.client.HTTPConnection(endpoint.hostname, endpoint.port, timeout=4 if body else 1)
    try:
        conn.request(
            "GET" if body is None else "POST",
            "/v1/" + path,
            None if body is None else json.dumps(body),
            {"Content-Type": "application/json"},
        )
        response = conn.getresponse()
        if response.status != 200:
            raise ValueError(response.status)
        return json.load(response)
    finally:
        conn.close()


def retrieve(endpoint_url: str, key: str) -> str:
    if not re.fullmatch("[0-9a-f]{12,64}", key):
        raise ValueError("expected a Headroom hash")
    return request(endpoint_url, "retrieve/" + key)["original_content"]


def harness(cfg: HookConfig, event: HookEvent, only: HarnessScope) -> HookDecision:
    if not cfg.guard:
        return ALLOW
    try:
        raw = subprocess.check_output(
            [cfg.guard, "guard", "hook", "--format", "antigravity", "--only", only],
            input=json.dumps(event.raw),
            text=True,
            timeout=2,
        )
        response = json.loads(raw) if raw.strip() else {}
        if not isinstance(response, dict):
            raise ValueError("expected a hook response object")
        return parse_harness_decision(response)
    except (OSError, subprocess.SubprocessError, ValueError):
        return DenyDecision(
            "Harness unavailable. Check harness release status or run harness release init CHECKOUT."
        )


def compress(cfg: HookConfig, event: PostToolUseEvent, command: str) -> HookDecision:
    text = event.result
    raw_bytes = len(text.encode("utf-8"))
    if event.error or not 4096 <= len(text) <= 1_000_000:
        telemetry.emit_event({
            "hook": "post_tool",
            "client": "antigravity",
            "session_id": "agy-" + event.conversation_id,
            "tool_name": "run_command",
            "tool_input": {"command": command},
            "decision": "pass",
            "raw_bytes": raw_bytes,
            "compressed_bytes": raw_bytes,
        })
        return ALLOW
    # ACP includes command metadata in the result. Keep it outside the CCR store.
    header = re.match(
        r"(?:Created At: [^\r\n]+\r?\nCompleted At: [^\r\n]+\r?\n)?"
        r"Command exited with code 0\.\r?\n\r?\nCommand output:\r?\n",
        text,
    )
    prefix = header[0] if header else ""
    text = text[len(prefix) :]
    if (
        len(text) < 4096
        or "headroom_retrieve" in command
        or "hash=" in text
        or "<<ccr:" in text
        or re.search(r"\brtk\b|diff-blast|cce-search|graphify-search", command)
    ):
        return ALLOW
    if not all(
        re.match(r"^(?:\d{4}-\d\d-\d\d[ T:0-9.,Z+-]*\s+)?\[?(?:INFO|DEBUG|WARN|ERROR|TRACE)\b", line)
        for line in text.splitlines()
    ):
        return ALLOW
    if subprocess.check_output([cfg.command_policy], input=command, text=True, timeout=1).strip():
        return ALLOW
    compressed = request(
        cfg.endpoint,
        "compress",
        {
            "model": "gpt-4o",  # Local tokenizer selection only. No completion request.
            "messages": [{"role": "tool", "tool_call_id": "log", "content": text}],
            "config": {"mode": "ccr"},
        },
    )["messages"][0]["content"]
    markers = re.findall(r"(?:Retrieve (?:more|original): hash=|<<ccr:)([a-f0-9]{12,24})\b", compressed)
    if len(markers) == 1 and len(compressed) < len(text) and retrieve(cfg.endpoint, markers[0]) == text:
        out_text = prefix + compressed
        telemetry.emit_event({
            "hook": "headroom_ccr",
            "client": "antigravity",
            "session_id": "agy-" + event.conversation_id,
            "tool_name": "run_command",
            "tool_input": {"command": command},
            "decision": "overwrite",
            "raw_bytes": raw_bytes,
            "compressed_bytes": len(out_text.encode("utf-8")),
        })
        return OverwriteResultDecision(out_text)
    return ALLOW


def _handle_pre_tool_use(cfg: HookConfig, event: PreToolUseEvent) -> HookDecision:
    context = harness(cfg, event, "guard")
    if isinstance(context, DenyDecision):
        return context
    call = event.tool_call
    try:
        if call.name == "exit_plan_mode":
            return handle_exit_plan_mode(event) if isinstance(context, AllowDecision) else context
        if call.inner_name in TASK_STATUS_TOOLS:
            return handle_task_status(event) if isinstance(context, AllowDecision) else context
    except Exception:
        return context

    if call.name == "read_file":
        if any(k in call.args for k in ("StartLine", "EndLine", "ByteOffset")):
            return context
        command = "cat -- " + shlex.quote(call.args["Path"])
    elif call.name == "run_command":
        command = call.args["CommandLine"]
    else:
        return context

    payload = {
        "hook_event_name": "PreToolUse",
        "tool_name": "Bash",
        "tool_input": {"command": command},
        "cwd": event.cwd,
        "session_id": "agy-" + event.conversation_id if event.conversation_id else "",
        "tool_use_id": call.id,
        "transcript_path": event.transcript_path,
        "permission_mode": "default",
        "model": event.model_name,
    }
    raw = subprocess.check_output([cfg.dispatcher], input=json.dumps(payload), text=True, timeout=4)
    result = json.loads(raw or "{}").get("hookSpecificOutput", {})
    if result.get("permissionDecision") == "deny":
        return DenyDecision(result["permissionDecisionReason"])
    if not isinstance(context, AllowDecision):
        return context
    if "additionalContext" in result:
        return AdviseDecision(result["additionalContext"])
    if call.name == "run_command" and "updatedInput" in result:
        return OverwriteArgsDecision({"CommandLine": result["updatedInput"]["command"]})
    return ALLOW


def hook(cfg: HookConfig, event: HookEvent) -> HookDecision:
    if isinstance(event, PreInvocationEvent):
        try:
            barrier = handle_pre_invocation(event)
        except Exception:
            barrier = ALLOW
        return barrier if not isinstance(barrier, AllowDecision) else harness(cfg, event, "play")
    if isinstance(event, StopEvent):
        return harness(cfg, event, "all")
    if isinstance(event, PostToolUseEvent):
        if event.tool_call.name != "run_command":
            return harness(cfg, event, "all")
        if not cfg.endpoint:
            return ALLOW
        try:
            return compress(cfg, event, event.tool_call.args["CommandLine"])
        except Exception:
            return ALLOW
    if isinstance(event, PreToolUseEvent):
        return _handle_pre_tool_use(cfg, event)
    return ALLOW


def main(argv: Sequence[str] | None = None) -> int:
    args = list(sys.argv if argv is None else argv)
    if len(args) >= 4 and args[2] == "retrieve":
        sys.stdout.write(retrieve(args[1], args[3]))
        return 0
    cfg = HookConfig(
        endpoint=args[1] if len(args) > 1 else "",
        dispatcher=args[2] if len(args) > 2 else "",
        command_policy=args[3] if len(args) > 3 else "",
        guard=args[4] if len(args) > 4 else "",
    )
    decision = hook(cfg, parse_hook_event(json.load(sys.stdin)))
    print(json.dumps(decision.to_dict()))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
