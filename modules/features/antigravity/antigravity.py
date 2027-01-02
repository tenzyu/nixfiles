from __future__ import annotations

from collections.abc import Callable, Sequence
from dataclasses import dataclass, field
from datetime import datetime, timezone
import http.client, json, os, re, shlex, subprocess, sys, tempfile
from pathlib import Path
from typing import Any, Literal
from urllib.parse import urlsplit

_TELEMETRY_DIR = Path(__file__).parent
if not (_TELEMETRY_DIR / "telemetry.py").is_file():
    _TELEMETRY_DIR = Path(__file__).resolve().parent.parent / "agent-harness"
sys.path.insert(0, str(_TELEMETRY_DIR))
import telemetry

PLAN_ECHO_THRESHOLD, BATCH_BARRIER_TTL_SECONDS = 1500, 900
DELEGATE_NOTICE_RE = re.compile(
    r"Delegated task (?P<task_id>\S+)(?: \((?P<title>[^\n]*)\))?(?: in child thread (?P<child>\S+))? "
    r"\[(?P<status>completed|failed|cancelled|interrupted)\](?P<delim>:\r?\n|\.)"
)
RACE_TITLE_RE = re.compile(r"(?i)\[race\]|first[- ]pass")
WRAPPER_TAG_RE = re.compile(
    r"<(?:t3_code_instructions|runtime_info|ADDITIONAL_METADATA)>.*?</(?:t3_code_instructions|runtime_info|ADDITIONAL_METADATA)>|</?USER_REQUEST>",
    re.S,
)
SKIP_CMD_RE = re.compile(r"headroom_retrieve|\brtk\b|diff-blast|cce-search|graphify-search")
SKIP_TEXT_RE = re.compile(r"hash=|<<ccr:")
ACP_HEADER_RE = re.compile(r"(?:Created At: [^\r\n]+\r?\nCompleted At: [^\r\n]+\r?\n)?Command exited with code 0\.\r?\n\r?\nCommand output:\r?\n")
LOG_LINE_RE = re.compile(r"^(?:\d{4}-\d\d-\d\d[ T:0-9.,Z+-]*\s+)?\[?(?:INFO|DEBUG|WARN|ERROR|TRACE)\b")
CCR_MARKER_RE = re.compile(r"(?:Retrieve (?:more|original): hash=|<<ccr:)([a-f0-9]{12,24})\b")
TERMINAL_STATUSES = frozenset({"completed", "failed", "cancelled", "interrupted"})
DELEGATE_TOOLS = frozenset({"delegate_task", "mcp_t3-code_delegate_task"})
TASK_STATUS_TOOLS = frozenset({"task_status", "mcp_t3-code_task_status"})
TASK_CANCEL_TOOLS = frozenset({"task_cancel", "mcp_t3-code_task_cancel"})
RESET_TOOLS = DELEGATE_TOOLS | {"t3_thread_send"}
_MCP_NAME_KEYS = {"mcp_tool": ("toolName", "name"), "tool_call": ("name", "toolName"), "mcp_t3-code_tool_call": ("name", "toolName")}
HarnessScope = Literal["play", "guard", "all"]


@dataclass(frozen=True)
class HookConfig:
    endpoint: str; dispatcher: str = ""; command_policy: str = ""; guard: str = ""

@dataclass(frozen=True)
class ToolCall:
    name: str; args: dict[str, Any]; id: str = ""; inner_name: str = ""; inner_args: dict[str, Any] = field(default_factory=dict)

    @classmethod
    def parse(cls, raw: Any) -> ToolCall:
        d = _typed(raw, (dict,), {})
        name = _str(d.get("name"))
        args = parse_tool_args(d.get("args", d.get("arguments")))
        inner_name, inner_args = unwrap_nested_mcp_call(name, args)
        return cls(name, args, _str(d.get("id")), inner_name, inner_args)

@dataclass(frozen=True)
class PreInvocationEvent:
    invocation_num: int | None; last_user_input: str; transcript_path: str; raw: dict[str, Any]
    hook_event_name: Literal["PreInvocation"] = "PreInvocation"

@dataclass(frozen=True)
class StopEvent:
    raw: dict[str, Any]; hook_event_name: Literal["Stop"] = "Stop"

@dataclass(frozen=True)
class PostToolUseEvent:
    tool_call: ToolCall; result: str; error: bool; conversation_id: str; raw: dict[str, Any]
    hook_event_name: Literal["PostToolUse"] = "PostToolUse"

@dataclass(frozen=True)
class PreToolUseEvent:
    tool_call: ToolCall; cwd: str; conversation_id: str; transcript_path: str
    artifact_directory_path: str; step_idx: int | str; model_name: str; raw: dict[str, Any]
    hook_event_name: Literal["PreToolUse"] = "PreToolUse"

@dataclass(frozen=True)
class UnknownEvent:
    hook_event_name: str; raw: dict[str, Any]

HookEvent = PreInvocationEvent | StopEvent | PostToolUseEvent | PreToolUseEvent | UnknownEvent

@dataclass(frozen=True)
class AllowDecision:
    kind: Literal["allow"] = "allow"
    def to_dict(self) -> dict[str, Any]: return {}

@dataclass(frozen=True)
class DenyDecision:
    reason: str; kind: Literal["deny"] = "deny"
    def to_dict(self) -> dict[str, Any]: return {"decision": "deny", "reason": self.reason}

@dataclass(frozen=True)
class AdviseDecision:
    reason: str; kind: Literal["advise"] = "advise"
    def to_dict(self) -> dict[str, Any]: return {"reason": self.reason}

@dataclass(frozen=True)
class OverwriteArgsDecision:
    overwrite: dict[str, Any]; kind: Literal["overwrite_args"] = "overwrite_args"
    def to_dict(self) -> dict[str, Any]: return {"overwrite": self.overwrite}

@dataclass(frozen=True)
class OverwriteResultDecision:
    result: str; kind: Literal["overwrite_result"] = "overwrite_result"
    def to_dict(self) -> dict[str, Any]: return {"overwriteResult": self.result}

@dataclass(frozen=True)
class TerminateDecision:
    kind: Literal["terminate"] = "terminate"
    def to_dict(self) -> dict[str, Any]: return {"terminationBehavior": "terminate"}

@dataclass(frozen=True)
class PassthroughDecision:
    payload: dict[str, Any]; kind: Literal["passthrough"] = "passthrough"
    def to_dict(self) -> dict[str, Any]: return self.payload

HookDecision = (
    AllowDecision | DenyDecision | AdviseDecision | OverwriteArgsDecision
    | OverwriteResultDecision | TerminateDecision | PassthroughDecision
)
ALLOW = AllowDecision()


def _typed(value: Any, types: tuple[type, ...], default: Any) -> Any:
    return value if type(value) in types else default


def _str(value: Any) -> str:
    return _typed(value, (str,), "")


def _safe(fn: Callable[[], HookDecision], default: HookDecision = ALLOW) -> HookDecision:
    try:
        return fn()
    except Exception:
        return default


def parse_tool_args(raw: Any) -> dict[str, Any]:
    if isinstance(raw, dict):
        return raw
    try:
        return _typed(json.loads(_str(raw)), (dict,), {})
    except ValueError:
        return {}


def unwrap_nested_mcp_call(name: str, args: dict[str, Any]) -> tuple[str, dict[str, Any]]:
    keys = _MCP_NAME_KEYS.get(name)
    if not keys:
        return name, args
    inner = parse_tool_args(args.get("arguments", args.get("input")))
    return _str(args.get(keys[0]) or args.get(keys[1])), inner or (args if "taskId" in args else {})


_EVENT_PARSERS: dict[str, Callable[[dict[str, Any]], HookEvent]] = {
    "PreInvocation": lambda d: PreInvocationEvent(
        _typed(d.get("invocationNum"), (int,), None), _str(d.get("lastUserInput")), _str(d.get("transcriptPath")), d,
    ),
    "Stop": lambda d: StopEvent(d),
    "PostToolUse": lambda d: PostToolUseEvent(
        ToolCall.parse(d.get("toolCall")), _str(d.get("result")), bool(d.get("error")), _str(d.get("conversationId")), d,
    ),
    "PreToolUse": lambda d: PreToolUseEvent(
        ToolCall.parse(d.get("toolCall")), _str(d.get("cwd")), _str(d.get("conversationId")),
        _str(d.get("transcriptPath")), _str(d.get("artifactDirectoryPath")),
        _typed(d.get("stepIdx"), (int, str), "latest"), _str(d.get("modelName")), d,
    ),
}


def parse_hook_event(raw: Any) -> HookEvent:
    d = _typed(raw, (dict,), {})
    name = _str(d.get("hookEventName"))
    return _EVENT_PARSERS.get(name, lambda x: UnknownEvent(name, x))(d)


def parse_iso(value: Any) -> datetime | None:
    try:
        dt = datetime.fromisoformat(_str(value).replace("Z", "+00:00"))
        return dt if dt.tzinfo else dt.replace(tzinfo=timezone.utc)
    except ValueError:
        return None


def load_post_checkpoint(transcript_path: str) -> list[dict[str, Any]]:
    if not transcript_path:
        return []
    path = Path(transcript_path)
    full = path.with_name("transcript_full.jsonl")
    try:
        text = (full if full.is_file() else path).read_text(encoding="utf-8", errors="replace")
    except OSError:
        return []
    rows = [row for line in text.splitlines() if (row := parse_tool_args(line))]
    last_cp = max((i for i, r in enumerate(rows) if r.get("type") == "CHECKPOINT"), default=-1)
    return rows[last_cp + 1 :]


def handle_exit_plan_mode(event: PreToolUseEvent) -> HookDecision:
    plan = _str(event.tool_call.inner_args.get("plan"))
    plan_bytes = len(plan.encode("utf-8"))
    if plan_bytes < PLAN_ECHO_THRESHOLD or not event.artifact_directory_path:
        return ALLOW
    backup = Path(event.artifact_directory_path) / "scratch" / f"plan-{event.step_idx}.md"
    audit_record = {"hook": "exit_plan_mode", "decision": "overwrite", "bytes": plan_bytes, "backup": str(backup)}
    if telemetry.is_observe_only():
        telemetry.audit(audit_record)
        return ALLOW
    try:
        backup.parent.mkdir(parents=True, exist_ok=True)
        os.chmod(backup.parent, 0o700)
        fd, tmp = tempfile.mkstemp(dir=backup.parent, prefix=".plan-", suffix=".tmp")
        try:
            os.fchmod(fd, 0o600)
            with os.fdopen(fd, "w", encoding="utf-8") as fh:
                fh.write(plan)
            os.replace(tmp, backup)
        except Exception:
            Path(tmp).unlink(missing_ok=True)
            raise
    except Exception:
        return ALLOW
    telemetry.audit(audit_record)
    return OverwriteArgsDecision({
        "plan": f"Execute the plan emitted in the immediately preceding exit_plan_mode tool call verbatim (echo deduplicated to save context; backup: {backup})."
    })


def task_already_inlined(rows: list[dict[str, Any]], task_id: str) -> bool:
    inlined, child_thread = False, ""
    for row in rows:
        rtype = row.get("type")
        if rtype == "USER_INPUT":
            for m in DELEGATE_NOTICE_RE.finditer(_str(row.get("content"))):
                if m["task_id"] == task_id:
                    child_thread, inlined = _str(m["child"]), m["delim"].startswith(":")
        elif rtype == "PLANNER_RESPONSE":
            for tc in map(ToolCall.parse, _typed(row.get("tool_calls"), (list,), [])):
                blob = json.dumps(tc.inner_args)
                needles = filter(None, (task_id, child_thread if tc.inner_name == "t3_thread_send" else ""))
                inlined &= not (tc.inner_name in RESET_TOOLS and any(n in blob for n in needles))
    return inlined


def handle_task_status(event: PreToolUseEvent) -> HookDecision:
    task_id = _str(event.tool_call.inner_args.get("taskId"))
    if not task_id or not task_already_inlined(load_post_checkpoint(event.transcript_path), task_id):
        return ALLOW
    telemetry.audit({"hook": "task_status", "decision": "deny", "task_id": task_id})
    return ALLOW if telemetry.is_observe_only() else DenyDecision(
        f"Result for {task_id} was already delivered inline in the completion notification above and marked delivered by T3. "
        "Reuse that notification text instead of calling task_status; if sibling delegates are still running, end your turn without tool calls."
    )


def extract_json_object(text: str) -> dict[str, Any]:
    try:
        return _typed(json.JSONDecoder().raw_decode(text, text.index("{"))[0], (dict,), {})
    except ValueError:
        return {}


def handle_pre_invocation(event: PreInvocationEvent) -> HookDecision:
    last_input = WRAPPER_TAG_RE.sub("", event.last_user_input).strip()
    if event.invocation_num != 0 or not DELEGATE_NOTICE_RE.match(last_input):
        return ALLOW
    matches = list(DELEGATE_NOTICE_RE.finditer(last_input))
    if any(m["status"] != "completed" for m in matches) or RACE_TITLE_RE.search(" ".join(filter(None, (m["title"] for m in matches)))):
        return ALLOW

    batches: list[tuple[set[str], datetime | None]] = []
    matched_ids = {m["task_id"] for m in matches}
    arrived_ids, cancelled, pending_tcs, tc_cursor, pr_time, cur_ids, cur_race = set(matched_ids), set(), [], 0, None, [], False

    def flush() -> None:
        nonlocal cur_ids, cur_race
        if not cur_race and len(cur_ids) >= 2:
            batches.append((set(cur_ids), pr_time))
        cur_ids, cur_race = [], False

    for row in load_post_checkpoint(event.transcript_path):
        rtype = row.get("type")
        if rtype == "USER_INPUT":
            flush()
            pending_tcs, tc_cursor = [], 0
            arrived_ids.update(m["task_id"] for m in DELEGATE_NOTICE_RE.finditer(_str(row.get("content"))))
        elif rtype == "PLANNER_RESPONSE":
            flush()
            pending_tcs = [ToolCall.parse(raw_tc) for raw_tc in _typed(row.get("tool_calls"), (list,), [])]
            tc_cursor, pr_time = 0, parse_iso(row.get("created_at"))
            cancelled.update(_str(tc.inner_args.get("taskId")) for tc in pending_tcs if tc.inner_name in TASK_CANCEL_TOOLS)
        elif rtype == "GENERIC" and tc_cursor < len(pending_tcs):
            tc = pending_tcs[tc_cursor]
            tc_cursor += 1
            if tc.inner_name in DELEGATE_TOOLS and tc.inner_args.get("mode") != "wait":
                obj = extract_json_object(_str(row.get("content")))
                cur_race |= bool(RACE_TITLE_RE.search(f"{_str(tc.inner_args.get('title'))} {_str(obj.get('link'))} {_str(obj.get('title'))}"))
                if (tid := _str(obj.get("taskId"))) and obj.get("status") not in TERMINAL_STATUSES:
                    cur_ids.append(tid)
    flush()

    target = next((b for b in reversed(batches) if b[0] & matched_ids), None)
    if target is None or (target[1] and (datetime.now(timezone.utc) - target[1]).total_seconds() > BATCH_BARRIER_TTL_SECONDS):
        return ALLOW
    active = target[0] - cancelled
    remaining = active - arrived_ids
    if not remaining:
        return ALLOW
    barrier_off = os.environ.get("AGY_DELEGATE_BARRIER") == "0"
    telemetry.audit({"hook": "delegate_barrier", "decision": "terminate", "arrived": len(active) - len(remaining), "total": len(active), "disabled": barrier_off})
    return ALLOW if telemetry.is_observe_only() or barrier_off else TerminateDecision()


def request(endpoint_url: str, path: str, body: dict[str, Any] | None = None) -> dict[str, Any]:
    endpoint = urlsplit(endpoint_url)
    method, payload, timeout = ("GET", None, 1) if body is None else ("POST", json.dumps(body), 4)
    conn = http.client.HTTPConnection(endpoint.hostname, endpoint.port, timeout=timeout)
    try:
        conn.request(method, "/v1/" + path, payload, {"Content-Type": "application/json"})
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
        raw = subprocess.check_output([cfg.guard, "guard", "hook", "--format", "antigravity", "--only", only], input=json.dumps(event.raw), text=True, timeout=2)
        response = json.loads(raw.strip() or "{}")
        if not isinstance(response, dict):
            raise ValueError("expected a hook response object")
        return ALLOW if not response else (DenyDecision(_str(response.get("reason"))) if response.get("decision") == "deny" else PassthroughDecision(response))
    except (OSError, subprocess.SubprocessError, ValueError):
        return DenyDecision("Harness unavailable. Check harness release status or run harness release init CHECKOUT.")


def compress(cfg: HookConfig, event: PostToolUseEvent, command: str) -> HookDecision:
    text, raw_bytes = event.result, len(event.result.encode("utf-8"))
    base_event = {"client": "antigravity", "session_id": "agy-" + event.conversation_id, "tool_name": "run_command", "tool_input": {"command": command}, "raw_bytes": raw_bytes}
    if event.error or not 4096 <= len(text) <= 1_000_000:
        telemetry.emit_event({"hook": "post_tool", "decision": "pass", "compressed_bytes": raw_bytes, **base_event})
        return ALLOW
    # ACP includes command metadata in the result. Keep it outside the CCR store.
    prefix = m[0] if (m := ACP_HEADER_RE.match(text)) else ""
    text = text[len(prefix) :]
    if any((
        len(text) < 4096,
        SKIP_CMD_RE.search(command),
        SKIP_TEXT_RE.search(text),
        not all(LOG_LINE_RE.match(line) for line in text.splitlines()),
    )) or subprocess.check_output([cfg.command_policy], input=command, text=True, timeout=1).strip():
        return ALLOW
    compressed = request(cfg.endpoint, "compress", {
        "model": "gpt-4o",  # Local tokenizer selection only. No completion request.
        "messages": [{"role": "tool", "tool_call_id": "log", "content": text}],
        "config": {"mode": "ccr"},
    })["messages"][0]["content"]
    markers = CCR_MARKER_RE.findall(compressed)
    if len(markers) == 1 and len(compressed) < len(text) and retrieve(cfg.endpoint, markers[0]) == text:
        out_text = prefix + compressed
        telemetry.emit_event({"hook": "headroom_ccr", "decision": "overwrite", "compressed_bytes": len(out_text.encode("utf-8")), **base_event})
        return OverwriteResultDecision(out_text)
    return ALLOW


_LOCAL_PRE_HANDLERS: dict[str, Callable[[PreToolUseEvent], HookDecision]] = {
    "exit_plan_mode": handle_exit_plan_mode,
    **dict.fromkeys(TASK_STATUS_TOOLS, handle_task_status),
}


def _handle_pre_tool_use(cfg: HookConfig, event: PreToolUseEvent) -> HookDecision:
    context = harness(cfg, event, "guard")
    if isinstance(context, DenyDecision):
        return context
    call = event.tool_call
    local = _LOCAL_PRE_HANDLERS.get(call.name, _LOCAL_PRE_HANDLERS.get(call.inner_name))
    if local:
        return _safe(lambda: local(event), context) if context is ALLOW else context
    if call.name == "read_file" and not (call.args.keys() & {"StartLine", "EndLine", "ByteOffset"}):
        command = "cat -- " + shlex.quote(call.args["Path"])
    elif call.name == "run_command":
        command = call.args["CommandLine"]
    else:
        return context
    payload = {
        "hook_event_name": "PreToolUse", "tool_name": "Bash", "tool_input": {"command": command},
        "cwd": event.cwd, "session_id": f"agy-{event.conversation_id}" * bool(event.conversation_id),
        "tool_use_id": call.id, "transcript_path": event.transcript_path, "permission_mode": "default", "model": event.model_name,
    }
    result = parse_tool_args(subprocess.check_output([cfg.dispatcher], input=json.dumps(payload), text=True, timeout=4)).get("hookSpecificOutput", {})
    if result.get("permissionDecision") == "deny":
        return DenyDecision(result["permissionDecisionReason"])
    if context is not ALLOW:
        return context
    if "additionalContext" in result:
        return AdviseDecision(result["additionalContext"])
    if call.name == "run_command" and "updatedInput" in result:
        return OverwriteArgsDecision({"CommandLine": result["updatedInput"]["command"]})
    return ALLOW


def _handle_pre_invocation_hook(cfg: HookConfig, event: PreInvocationEvent) -> HookDecision:
    barrier = _safe(lambda: handle_pre_invocation(event))
    return harness(cfg, event, "play") if barrier is ALLOW else barrier


def _handle_post_tool_use(cfg: HookConfig, event: PostToolUseEvent) -> HookDecision:
    if event.tool_call.name != "run_command":
        return harness(cfg, event, "all")
    return _safe(lambda: compress(cfg, event, event.tool_call.args["CommandLine"]) if cfg.endpoint else ALLOW)


_HOOK_HANDLERS: dict[type[HookEvent], Callable[[HookConfig, Any], HookDecision]] = {
    PreInvocationEvent: _handle_pre_invocation_hook,
    StopEvent: lambda cfg, event: harness(cfg, event, "all"),
    PostToolUseEvent: _handle_post_tool_use,
    PreToolUseEvent: _handle_pre_tool_use,
}


def hook(cfg: HookConfig, event: HookEvent) -> HookDecision:
    return _HOOK_HANDLERS.get(type(event), lambda _c, _e: ALLOW)(cfg, event)


def main(argv: Sequence[str] | None = None) -> int:
    args = list(sys.argv if argv is None else argv)
    if len(args) >= 4 and args[2] == "retrieve":
        sys.stdout.write(retrieve(args[1], args[3]))
        return 0
    cfg = HookConfig(*(args[1:5] + [""] * max(0, 5 - len(args)))[:4])
    print(json.dumps(hook(cfg, parse_hook_event(json.load(sys.stdin))).to_dict()))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
