import json
import os
from pathlib import Path
import re
import sys
import time
import tomllib


MARKER_RE = re.compile(r"\[deck:([A-Za-z0-9_+.-]+)\]")
PRINCIPLE_RE = re.compile(r"\[(?:principle|p):([A-Za-z0-9_,-]+)\]")
SLUG_RE = re.compile(r"^[a-z0-9][a-z0-9-]*$")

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


def _iter_event_strings(event: dict):
    for field in ("lastUserInput", "prompt", "task"):
        val = event.get(field)
        if isinstance(val, str):
            yield val
    tool_input = event.get("tool_input") or (event.get("toolCall") or {}).get("args") or {}
    if isinstance(tool_input, str):
        yield tool_input
        try:
            tool_input = json.loads(tool_input)
        except ValueError:
            tool_input = {}
    if isinstance(tool_input, dict):
        for val in tool_input.values():
            if isinstance(val, str):
                yield val


def detect_card(event: dict) -> str:
    env_card = os.environ.get("HARNESS_ARENA_CARD", "").strip()
    if env_card:
        return env_card
    for text in _iter_event_strings(event):
        m = MARKER_RE.search(text)
        if m:
            return m.group(1)
    return ""


def detect_principles(event: dict) -> list[str]:
    slugs: list[str] = []
    seen: set[str] = set()
    for text in _iter_event_strings(event):
        for m in PRINCIPLE_RE.finditer(text):
            for raw in m.group(1).split(","):
                slug = raw.strip().lower()
                if slug.startswith("principle-"):
                    slug = slug[len("principle-") :]
                if slug and SLUG_RE.match(slug) and slug not in seen:
                    seen.add(slug)
                    slugs.append(slug)
    return slugs


def _principles_dir() -> Path | None:
    candidates = []
    env_dir = os.environ.get("HARNESS_PRINCIPLES_DIR", "").strip()
    if env_dir:
        candidates.append(Path(env_dir))
    if root := os.environ.get("AGENT_HARNESS_ROOT"):
        candidates.append(Path(root) / "decks" / "principles")
    candidates.extend([
        Path.home() / ".agents" / "principles",
        Path.home() / "dev" / "agent-harness" / "decks" / "principles",
    ])
    for path in candidates:
        if path.is_dir():
            return path
    return None


def _strip_frontmatter(text: str) -> str:
    if text.startswith("---\n"):
        parts = text.split("---\n", 2)
        if len(parts) == 3:
            return parts[2].strip()
    return text.strip()


def _aliases(pdir: Path) -> dict[str, str]:
    aliases = {"serialize-shared-state-mutations": "separate-before-serializing-shared-state"}
    try:
        with (pdir.resolve().parent / "decks.toml").open("rb") as handle:
            table = tomllib.load(handle).get("principle_aliases", {})
    except (ValueError, OSError):
        return aliases
    if isinstance(table, dict):
        aliases.update((alias, target) for alias, target in table.items()
                       if isinstance(target, str) and SLUG_RE.fullmatch(target))
    return aliases


def _load_principle(pdir: Path, slug: str) -> str:
    path = pdir / f"principle-{slug}.md"
    if not path.is_file():
        return ""
    try:
        return _strip_frontmatter(path.read_text(encoding="utf-8", errors="replace"))
    except OSError:
        return ""


def _claim_stamp(session: str, key: str) -> bool:
    if not session:
        return True
    cache_home = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache"))
    state_dir = cache_home / "agent-hooks" / "deck-state"
    state_dir.mkdir(parents=True, exist_ok=True)
    stamp = state_dir / f"{re.sub(r'[^a-zA-Z0-9_-]', '_', session)}.{re.sub(r'[^a-zA-Z0-9_+-]', '_', key)}"
    if stamp.exists():
        return False
    stamp.write_text(str(int(time.time())), encoding="utf-8")
    return True


def _record(session_id: str, card: str, byte_len: int, principle: str = "") -> None:
    try:
        cache_home = Path(os.environ.get("XDG_CACHE_HOME") or (Path.home() / ".cache"))
        out_dir = cache_home / "agent-hooks"
        out_dir.mkdir(parents=True, exist_ok=True)
        os.chmod(out_dir, 0o700)
        row = {
            "time": time.time(),
            "hook": "deck_inject",
            "session_id": session_id,
            "bytes": byte_len,
            "decision": "inject",
        }
        if card:
            row["card"] = card
        if principle:
            row["principle"] = principle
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
    session = str(event.get("session_id") or event.get("conversationId") or "")
    chunks: list[str] = []

    card = detect_card(event)
    if card in CARDS and _claim_stamp(session, card):
        label, objective, blindspot, principles = CARDS[card]
        chunk = (
            f"Enforced deck card [deck:{card}] ({label}): "
            f"Objective={objective}. Blindspot(preferences only)={blindspot}. "
            f"Principles={principles}."
        )
        _record(session, card, len(chunk.encode("utf-8")))
        chunks.append(chunk)

    slugs = detect_principles(event)
    pdir = _principles_dir() if slugs else None
    aliases = _aliases(pdir) if pdir else {}
    for raw in slugs:
        if pdir is None:
            break
        slug = aliases.get(raw, raw)
        body = _load_principle(pdir, slug)
        if not body or not _claim_stamp(session, f"principle-{slug}"):
            continue
        chunk = f"On-demand principle [p:{slug}]:\n{body}"
        _record(session, "", len(chunk.encode("utf-8")), principle=slug)
        chunks.append(chunk)

    if not chunks:
        return 0
    ctx = "\n\n".join(chunks)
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
