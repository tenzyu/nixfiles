import json
import os
from pathlib import Path
import shlex
import sys
import time


def first_program(command: str) -> str:
    try:
        argv = shlex.split(command)
    except ValueError:
        return ""
    if not argv:
        return ""
    prog = Path(argv[0]).name
    if prog == "rtk" and len(argv) > 1:
        return Path(argv[1]).name
    return prog


def record(entry: dict) -> None:
    try:
        cache_home = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache"))
        out_dir = cache_home / "agent-hooks"
        out_dir.mkdir(parents=True, exist_ok=True)
        os.chmod(out_dir, 0o700)
        row = {
            "time": time.time(),
            "observe": os.environ.get("AGENT_HOOKS_OBSERVE_ONLY") == "1",
            **entry,
        }
        with (out_dir / "events.jsonl").open("a", encoding="utf-8") as fh:
            fh.write(json.dumps(row, sort_keys=True) + "\n")
    except Exception:
        pass


def main() -> int:
    os.umask(0o077)
    try:
        payload = json.load(sys.stdin)
    except Exception:
        return 0
    if not isinstance(payload, dict):
        return 0
    cmd = ""
    tool_input = payload.get("tool_input")
    if isinstance(tool_input, dict):
        cmd = str(tool_input.get("command") or "")
    entry = {
        "hook": payload.get("hook", "dispatch"),
        "client": payload.get("client", "codex"),
        "session_id": str(payload.get("session_id") or ""),
        "tool": str(payload.get("tool_name") or "Bash"),
        "program": payload.get("program") or first_program(cmd),
        "decision": str(payload.get("decision") or "pass"),
        "raw_bytes": int(payload.get("raw_bytes", len(cmd.encode("utf-8"))) or 0),
        "compressed_bytes": int(payload.get("compressed_bytes", len(cmd.encode("utf-8"))) or 0),
    }
    if payload.get("detail"):
        entry["detail"] = str(payload["detail"])
    record(entry)
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
