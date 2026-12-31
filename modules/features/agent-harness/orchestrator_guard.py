import fcntl
import hashlib
import json
import os
from pathlib import Path
import re
import shlex
import stat
import sys
import tempfile
import time


SHELL_TOOLS = frozenset({"run_command", "Bash", "exec_command", "shell_command", "Shell"})
PLAY_READ_COMMANDS = frozenset({"draw", "cards", "decks", "show", "scaffolds", "dict"})
SHELL_META_RE = re.compile(r"[;&|`><$\n\r*?~\\{}()]")
ROLE_MARKER = re.compile(r"(?<![\w$-])\$orchestrator(?:-off)?(?![\w-])|\[role:(?:orchestrator|default)\]")
DELEGATE_REASON = (
    "Orchestrator mode active: delegate codebase reads/investigations ($why/$how) "
    "to a Scout/Worker instead of spending parent context"
)
CONTROL_TOOLS = frozenset({
    "delegate_task", "orchestrator_capabilities", "manage_task", "task_status", "task_cancel",
    "spawn_agent", "send_message", "wait_agent", "list_agents", "interrupt_agent", "followup_task",
    "update_plan", "request_user_input", "request_user_input_async", "send_message_to_user_async",
    "Agent", "Task", "TodoWrite", "AskUserQuestion", "exit_plan_mode",
})


def private_directory(path: Path) -> Path:
    path.mkdir(mode=0o700, parents=True, exist_ok=True)
    fd = os.open(path, os.O_RDONLY | os.O_DIRECTORY | os.O_NOFOLLOW)
    try:
        if stat.S_IMODE(os.fstat(fd).st_mode) != 0o700:
            os.fchmod(fd, 0o700)
    finally:
        os.close(fd)
    return path


def session_role_path(session: str) -> Path:
    directory = private_directory(Path(os.environ.get("XDG_CACHE_HOME") or Path.home() / ".cache") / "agent-hooks")
    directory = private_directory(directory / "role-state")
    # Reserve the ~ namespace for IDs that cannot be used as a single filename.
    if re.fullmatch(r"[a-zA-Z0-9_-][a-zA-Z0-9_.-]{0,127}", session):
        return directory / session
    return directory / ("~" + hashlib.sha256(session.encode("utf-8")).hexdigest())


def latch(path: Path):
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as handle:
        temp = Path(handle.name)
        try:
            handle.write(b"orchestrator")
            handle.flush()
            temp.replace(path)
        finally:
            temp.unlink(missing_ok=True)


def session_orchestrator(event: dict) -> bool:
    """Only top-level user text can switch roles. Never interpret tool arguments."""
    marker = None
    for key in ("lastUserInput", "prompt", "task"):
        text = event.get(key)
        if isinstance(text, str):
            for match in ROLE_MARKER.finditer(text):
                marker = match.group()
            if marker:
                break

    session = str(event.get("session_id") or event.get("conversationId") or "")
    enabled = marker in ("$orchestrator", "[role:orchestrator]")
    if not session:
        return enabled
    try:
        path = session_role_path(session)
        if marker:
            if enabled:
                latch(path)
            else:
                path.unlink(missing_ok=True)
            return enabled
        # File presence is the latch. Never follow a symlink to read its contents.
        try:
            path.lstat()
        except FileNotFoundError:
            return False
        return True
    except (OSError, ValueError):
        # A broken cache must not silently grant repository access.
        return True


def orchestrator_active(event: dict) -> bool:
    role = os.environ.get("AGENT_ROLE") or event.get("agent_role") or ""
    return str(role).strip().lower() == "orchestrator" or os.environ.get("HARNESS_ORCHESTRATOR") == "1"


def is_allowed_harness_command(args: list[str]) -> bool:
    if not args or args == ["--help"] or args == ["-h"]:
        return True
    command, *rest = args
    if rest in (["--help"], ["-h"]):
        return command in {"play", "route", "guard", "layers", "doctor"}
    sub = rest[0] if rest else ""
    flags = {item.split("=", 1)[0] for item in rest if item.startswith("-")}
    if command == "play":
        return sub in PLAY_READ_COMMANDS and not ({"-o", "--output"} & flags or any(
            item.startswith("-o") for item in rest[1:]
        ))
    if command == "route":
        return sub in {"resolve", "phase", "preflight"}
    if command == "layers":
        return not ({"--write-json", "--html", "--update-baseline", "-o", "--output"} & flags or any(
            item.startswith("-o") for item in rest
        ))
    if command == "doctor":
        return not rest or all(item == "--json" for item in rest) or (
            next((item for item in rest if item != "--json"), "") == "observe"
        )
    return False


def allowed_command(command: str) -> bool:
    if not command.strip() or SHELL_META_RE.search(command):
        return False
    try:
        argv = shlex.split(command)
    except ValueError:
        return False
    if argv in (["git", "status", "--short"], ["git", "worktree", "list"]):
        return True
    return bool(argv) and argv[0] == "harness" and is_allowed_harness_command(argv[1:])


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
    # Process prompts even when an explicit role independently enforces the boundary.
    active = session_orchestrator(event) or orchestrator_active(event)
    tool, args = _extract_tool_and_args(event)
    if not active or not tool:
        return "pass", ""
    if tool == "mcp_tool":
        tool = str(args.get("toolName") or args.get("name") or "")
        args = {}
    tool = tool.rsplit("__", 1)[-1].removeprefix("mcp_t3-code_")
    if tool in CONTROL_TOOLS or tool.startswith("t3_thread_"):
        return "pass", "control plane"
    if tool in SHELL_TOOLS:
        commands = [args[key] for key in ("CommandLine", "command", "cmd") if key in args]
        if len(commands) == 1 and isinstance(commands[0], str) and allowed_command(commands[0]):
            return "pass", "read-only command"
    return "deny", DELEGATE_REASON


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
    decision, reason = evaluate(event)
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

    if reason:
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
