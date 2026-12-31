import fcntl
import json
import os
from pathlib import Path
import re
import shlex
import shutil
import sys
import time


def candidate(command, cwd):
    args = shlex.split(command)
    if args[:2] == ["cat", "--"]:
        args.pop(1)
    if args[:1] == ["cat"] and len(args) == 2 and not args[1].startswith("-"):
        path = (cwd / args[1]).resolve(strict=True)
        if path.is_file():
            stat = path.stat()
            return "file", str(path), stat.st_mtime_ns, stat.st_size
    if args in (["rg", "--files"], ["find", "."], ["ls", "-R"]):
        if any((p / ".git").exists() for p in (cwd, *cwd.parents)) and (
            shutil.which("cce-search") or shutil.which("graphify-search") or shutil.which("graphify-index")
        ):
            return "scan", str(cwd), 0, 0


def decide(payload):
    session = payload.get("session_id", "")
    if not re.fullmatch(r"[a-zA-Z0-9_-]{1,128}", session):
        return
    cwd = Path(payload.get("cwd") or os.getcwd()).resolve()
    item = candidate(payload["tool_input"]["command"], cwd)
    home = Path(os.getenv("XDG_CACHE_HOME") or Path.home() / ".cache") / "agent-hooks"
    state = home / "state" / (session + ".json")
    if not item and not state.exists():
        return
    state.parent.mkdir(parents=True, exist_ok=True)
    with state.with_suffix(".lock").open("a") as lock:
        fcntl.flock(lock, fcntl.LOCK_EX)
        try:
            data = json.loads(state.read_text())
        except (FileNotFoundError, ValueError):
            data = {}
        now = time.time()
        turn_id = payload.get("turn_id")
        turn = data.get("turn", 0) + int(not turn_id or data.get("id") != turn_id)
        records = {k: v for k, v in data.get("records", {}).items()
                   if 0 <= now - v["time"] < 900 and turn - v["turn"] < 10}
        count = 0
        if item:
            kind, path, mtime, size = item
            old = records.get(path, {})
            same = old.get("mtime") == mtime and old.get("size") == size
            count = 1 + (old["count"] if same else 0)
            if count > 2 and data.get("last") != path:
                count = 2
            records[path] = dict(mtime=mtime, size=size, count=count,
                                 turn=old["turn"] if same else turn,
                                 time=old["time"] if same else now)
        tmp = state.with_suffix(".tmp")
        tmp.write_text(json.dumps(dict(turn=turn, id=turn_id, last=path if item else None, records=records)))
        tmp.replace(state)
    if not item:
        return
    observe = os.getenv("AGENT_HOOKS_OBSERVE_ONLY") == "1"
    decision = "deny" if count >= 3 else "soft" if count == 2 else "pass"
    with (home / "audit.jsonl").open("a") as audit:
        print(json.dumps(dict(time=int(now), turn=turn, decision=decision, observe=observe)), file=audit)
    if count < 2 or observe:
        print("pass")
        return
    if kind == "file":
        search = "cce-search 'symbol' or " if shutil.which("cce-search") else ""
        message = f"Recently read unchanged file. Use {search}sed -n '1,60p' -- FILE."
    else:
        search = " or graphify-search NAME" if shutil.which("graphify-search") else ""
        message = f"Limit the scan with rg --files -g '*.py'{search}."
    output = dict(hookEventName="PreToolUse")
    if count == 2:
        output["additionalContext"] = message
    else:
        output.update(permissionDecision="deny", permissionDecisionReason=message)
    print(json.dumps(dict(hookSpecificOutput=output)))


os.umask(0o077)
try:
    decide(json.load(sys.stdin))
except Exception:
    print("pass")
