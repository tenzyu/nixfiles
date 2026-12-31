import json
import os
from pathlib import Path
import re
import sys
import time


MARKER_RE = re.compile(r"\[deck:([A-Za-z0-9_+.-]+)\]")

CARDS = {
    "A": (
        "A Minimalist",
        "Remove a component or justify why none can go",
        "Future flexibility",
        "principle-laziness-protocol, principle-subtract-before-you-add, principle-minimize-reader-load, principle-migrate-callers-then-delete-legacy-apis",
    ),
    "B": (
        "B Domain & Shape",
        "Make an invalid state unrepresentable",
        "Migration convenience",
        "principle-foundational-thinking, principle-redesign-from-first-principles, principle-model-the-domain, principle-type-system-discipline, principle-boundary-discipline",
    ),
    "C": (
        "C Systems & Ops",
        "Survive interruption and replay",
        "Elegance of the public API",
        "principle-make-operations-idempotent, principle-separate-before-serializing-shared-state, principle-explain-the-number, principle-experience-first, principle-build-the-lever, principle-encode-lessons-in-structure",
    ),
    "D": (
        "D Premise-Killer",
        "Eliminate the need for the requested mechanism",
        "Sunk costs and consensus",
        "principle-attack-the-premise, principle-fix-root-causes, principle-test-behavior-not-implementation",
    ),
    "+nix": (
        "+nix",
        "Resolve ownership at evaluation time",
        "Runtime convenience",
        "principle-foundational-thinking, principle-model-the-domain, principle-type-system-discipline",
    ),
    "+rust": (
        "+rust",
        "Minimize shared ownership and allocation",
        "Broad framework reuse",
        "principle-laziness-protocol, principle-subtract-before-you-add, principle-minimize-reader-load",
    ),
    "+ml": (
        "+ml",
        "Reject improvements explained by leakage",
        "Headline aggregate score",
        "principle-attack-the-premise, principle-fix-root-causes, principle-test-behavior-not-implementation",
    ),
    "+ux": (
        "+ux",
        "Minimize failed user journeys",
        "Internal symmetry",
        "principle-experience-first, principle-make-operations-idempotent, principle-explain-the-number",
    ),
}


def detect_card(event: dict) -> str:
    env_card = os.environ.get("HARNESS_ARENA_CARD", "").strip()
    if env_card:
        return env_card
    for field in ("lastUserInput", "prompt", "task"):
        val = event.get(field)
        if isinstance(val, str):
            m = MARKER_RE.search(val)
            if m:
                return m.group(1)
    tool_input = event.get("tool_input") or (event.get("toolCall") or {}).get("args") or {}
    if isinstance(tool_input, str):
        m = MARKER_RE.search(tool_input)
        if m:
            return m.group(1)
        try:
            tool_input = json.loads(tool_input)
        except ValueError:
            tool_input = {}
    if isinstance(tool_input, dict):
        for val in tool_input.values():
            if isinstance(val, str):
                m = MARKER_RE.search(val)
                if m:
                    return m.group(1)
    return ""


def _record(session_id: str, card: str, byte_len: int) -> None:
    try:
        cache_home = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache"))
        out_dir = cache_home / "agent-hooks"
        out_dir.mkdir(parents=True, exist_ok=True)
        os.chmod(out_dir, 0o700)
        row = {
            "time": time.time(),
            "hook": "deck_inject",
            "session_id": session_id,
            "card": card,
            "bytes": byte_len,
            "decision": "inject",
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
    card = detect_card(event)
    if card not in CARDS:
        return 0
    session = str(event.get("session_id") or event.get("conversationId") or "")
    if session:
        cache_home = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache"))
        state_dir = cache_home / "agent-hooks" / "deck-state"
        state_dir.mkdir(parents=True, exist_ok=True)
        stamp = state_dir / f"{re.sub(r'[^a-zA-Z0-9_-]', '_', session)}.{re.sub(r'[^a-zA-Z0-9_+-]', '_', card)}"
        if stamp.exists():
            return 0
        stamp.write_text(str(int(time.time())), encoding="utf-8")

    label, objective, blindspot, principles = CARDS[card]
    ctx = (
        f"Enforced deck card [deck:{card}] ({label}): "
        f"Objective={objective}. Blindspot(preferences only)={blindspot}. "
        f"Principles={principles}."
    )
    _record(session, card, len(ctx.encode("utf-8")))
    if fmt == "antigravity":
        print(json.dumps({"reason": ctx}))
    else:
        print(json.dumps({
            "hookSpecificOutput": {
                "hookEventName": event.get("hook_event_name") or "PreToolUse",
                "additionalContext": ctx,
            }
        }))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
