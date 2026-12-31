import fcntl
import json
import os
from pathlib import Path
import re
import shlex
import sys
import time


WRITE_TOOLS = frozenset({
    "write_file",
    "edit_file",
    "replace_file_content",
    "multi_replace_file_content",
    "apply_patch",
    "Write",
    "Edit",
})
SHELL_TOOLS = frozenset({"run_command", "Bash", "exec_command"})
READ_TOOLS = frozenset({"read_file", "Read"})
MAP_BINARIES = frozenset({
    "cce-search",
    "graphify-search",
    "graphify-index",
    "diff-blast",
    "harness-route",
    "harness-deck",
    "harness-observe",
    "harness-guard",
})
SHELL_META_RE = re.compile(r"[;&|`><]|\$\(|\n")


def is_orchestrator(event: dict) -> bool:
    role = (
        os.environ.get("AGENT_ROLE")
        or event.get("agent_role")
        or ("orchestrator" if os.environ.get("HARNESS_ORCHESTRATOR") == "1" else "")
    )
    return str(role).strip().lower() == "orchestrator"


def is_allowed_map_command(command: str) -> tuple[bool, str]:
    cmd = command.strip()
    if not cmd:
        return False, "empty command"
    if SHELL_META_RE.search(cmd):
        return False, "shell pipelines, chaining, redirection, and subshells are blocked in orchestrator mode"
    try:
        argv = shlex.split(cmd)
    except ValueError as exc:
        return False, f"unparseable command: {exc}"
    if not argv:
        return False, "empty argv"
    prog = Path(argv[0]).name
    if prog in MAP_BINARIES:
        return True, prog
    if prog == "git":
        idx = 1
        while idx < len(argv) and argv[idx].startswith("-"):
            idx += 2 if argv[idx] in ("-C", "-c", "--git-dir", "--work-tree") else 1
        sub = argv[idx] if idx < len(argv) else ""
        rest = argv[idx + 1 :]
        if sub in ("status", "rev-parse", "branch", "log"):
            return True, f"git {sub}"
        if sub == "diff" and any(f in rest for f in ("--stat", "--name-only", "--name-status", "--shortstat")):
            return True, "git diff --stat"
        return False, f"git {sub or '?'} exceeds orchestrator map-only boundary; use git diff --stat or delegate"
    if prog == "rg" and "--files" in argv[1:]:
        return True, "rg --files"
    return False, f"command {prog!r} is outside orchestrator map tools; delegate execution via delegate_task"


def _consume_budget(session_id: str, added_bytes: int, max_bytes: int) -> tuple[bool, int]:
    if not session_id:
        return added_bytes <= max_bytes, added_bytes
    safe = re.sub(r"[^a-zA-Z0-9_-]", "_", session_id)[:128]
    cache_home = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache"))
    state_dir = cache_home / "agent-hooks" / "orch-budget"
    state_dir.mkdir(parents=True, exist_ok=True)
    state_file = state_dir / f"{safe}.json"
    with state_file.with_suffix(".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            data = json.loads(state_file.read_text(encoding="utf-8"))
        except (FileNotFoundError, ValueError):
            data = {"bytes": 0, "reads": 0}
        projected = int(data.get("bytes", 0)) + added_bytes
        if projected > max_bytes:
            return False, projected
        data["bytes"] = projected
        data["reads"] = int(data.get("reads", 0)) + 1
        tmp = state_file.with_suffix(".tmp")
        tmp.write_text(json.dumps(data), encoding="utf-8")
        tmp.replace(state_file)
        return True, projected


def _extract_tool_and_args(event: dict) -> tuple[str, dict]:
    tool_call = event.get("toolCall") or {}
    tool = event.get("tool_name") or tool_call.get("name") or ""
    raw_args = event.get("tool_input") if "tool_input" in event else tool_call.get("args", {})
    if isinstance(raw_args, str):
        try:
            args = json.loads(raw_args)
        except ValueError:
            args = {}
    else:
        args = raw_args if isinstance(raw_args, dict) else {}
    return str(tool), args


def evaluate_poll_guard(event: dict) -> tuple[str, str]:
    try:
        cooldown = float(os.environ.get("HARNESS_POLL_COOLDOWN_SEC", "60"))
    except ValueError:
        return "pass", ""
    if cooldown <= 0:
        return "pass", ""
    tool, args = _extract_tool_and_args(event)
    if tool != "manage_task" or str(args.get("Action") or "").lower() != "status":
        return "pass", ""
    task_id = str(args.get("TaskId") or "").strip()
    if not task_id:
        return "pass", ""
    session_id = str(event.get("session_id") or event.get("conversationId") or "default")
    key = f"{session_id}|{task_id}"
    now = time.time()
    try:
        cache_home = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache"))
        out_dir = cache_home / "agent-hooks"
        out_dir.mkdir(parents=True, exist_ok=True)
        state_file = out_dir / "poll-state.json"
        with state_file.with_suffix(".lock").open("a") as lock:
            fcntl.flock(lock, fcntl.LOCK_EX)
            try:
                data = json.loads(state_file.read_text(encoding="utf-8"))
                if not isinstance(data, dict):
                    data = {}
            except (FileNotFoundError, ValueError):
                data = {}
            # Prune stale entries older than 1 hour
            data = {k: v for k, v in data.items() if isinstance(v, (int, float)) and now - v < 3600}
            prev = data.get(key)
            if isinstance(prev, (int, float)) and (now - prev) < cooldown:
                return (
                    "deny",
                    f"Background tasks wake you automatically on completion. Wait for notification instead of polling manage_task(status) (cooldown: {int(cooldown)}s).",
                )
            data[key] = now
            tmp = state_file.with_suffix(".tmp")
            tmp.write_text(json.dumps(data), encoding="utf-8")
            tmp.replace(state_file)
    except Exception:
        return "pass", ""
    return "pass", ""


def evaluate(event: dict) -> tuple[str, str]:
    if not is_orchestrator(event):
        return "pass", ""
    tool, args = _extract_tool_and_args(event)

    max_lines = int(os.environ.get("HARNESS_ORCH_MAX_LINES", "60"))
    max_bytes = int(os.environ.get("HARNESS_ORCH_MAX_BYTES", "24000"))
    session_id = str(event.get("session_id") or event.get("conversationId") or "")

    if tool in WRITE_TOOLS:
        return "deny", f"Orchestrator boundary blocked {tool}. Delegate edits via delegate_task."
    if tool in SHELL_TOOLS:
        command = args.get("CommandLine") or args.get("command") or ""
        ok, detail = is_allowed_map_command(command)
        return ("pass", detail) if ok else ("deny", f"Orchestrator boundary blocked command: {detail}.")
    if tool in READ_TOOLS:
        start = args.get("StartLine", args.get("offset"))
        end = args.get("EndLine")
        limit = args.get("limit")
        if start is not None and end is not None:
            span = int(end) - int(start) + 1
        elif limit is not None:
            span = int(limit)
        else:
            return "deny", f"Orchestrator full-file read denied. Use cce-search/graphify-search or <= {max_lines} lines."
        if span <= 0 or span > max_lines:
            return "deny", f"Orchestrator read span ({span} lines) exceeds microscope cap ({max_lines} lines)."
        est_bytes = span * 80
        path_str = args.get("Path") or args.get("file_path")
        if isinstance(path_str, str) and Path(path_str).is_file():
            try:
                lines = Path(path_str).read_text(encoding="utf-8", errors="replace").splitlines()
                s_idx = max(0, int(start or 1) - 1)
                est_bytes = sum(len(line.encode("utf-8")) + 1 for line in lines[s_idx : s_idx + span])
            except OSError:
                pass
        within, total = _consume_budget(session_id, est_bytes, max_bytes)
        if not within:
            return "deny", f"Orchestrator session read budget exceeded ({total} > {max_bytes} bytes)."
        return "pass", f"microscope:{span}L/{est_bytes}B"
    return "pass", ""


def _record(event: dict, decision: str, detail: str, hook_name: str = "orchestrator_guard") -> None:
    try:
        cache_home = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache"))
        out_dir = cache_home / "agent-hooks"
        out_dir.mkdir(parents=True, exist_ok=True)
        os.chmod(out_dir, 0o700)
        tool = event.get("tool_name") or (event.get("toolCall") or {}).get("name") or ""
        row = {
            "time": time.time(),
            "hook": hook_name,
            "session_id": str(event.get("session_id") or event.get("conversationId") or ""),
            "tool": tool,
            "decision": decision,
            "observe": os.environ.get("AGENT_HOOKS_OBSERVE_ONLY") == "1",
            "detail": detail,
        }
        with (out_dir / "events.jsonl").open("a", encoding="utf-8") as fh:
            fh.write(json.dumps(row, sort_keys=True) + "\n")
    except Exception:
        pass


def main() -> int:
    os.umask(0o077)
    fmt = sys.argv[1] if len(sys.argv) > 1 else "codex"
    try:
        event = json.load(sys.stdin)
    except Exception:
        return 0
    poll_dec, poll_reason = evaluate_poll_guard(event)
    if poll_dec == "deny":
        _record(event, poll_dec, poll_reason, hook_name="poll_guard")
        if os.environ.get("AGENT_HOOKS_OBSERVE_ONLY") == "1":
            return 0
        if fmt == "antigravity":
            print(json.dumps({"decision": "deny", "reason": poll_reason}))
        else:
            print(json.dumps({
                "hookSpecificOutput": {
                    "hookEventName": event.get("hook_event_name") or "PreToolUse",
                    "permissionDecision": "deny",
                    "permissionDecisionReason": poll_reason,
                }
            }))
        return 0

    decision, reason = evaluate(event)
    if decision == "deny" or is_orchestrator(event):
        _record(event, decision, reason)
    if decision != "deny" or os.environ.get("AGENT_HOOKS_OBSERVE_ONLY") == "1":
        return 0
    if fmt == "antigravity":
        print(json.dumps({"decision": "deny", "reason": reason}))
    else:
        print(json.dumps({
            "hookSpecificOutput": {
                "hookEventName": event.get("hook_event_name") or "PreToolUse",
                "permissionDecision": "deny",
                "permissionDecisionReason": reason,
            }
        }))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
