"""Run RTK's native Codex hook for conservative, simple inspection commands.

Do not hide a mutating command or shell composition from Codex's classifier.
The normal Codex approval and sandbox checks still run after native rewriting.
"""
import json
import re
import subprocess
import sys

SAFE = (
    r"git status(?: (?:--short|-s|--branch|-b|--porcelain(?:=v1)?|--untracked-files=(?:no|normal|all)))*",
    r"git diff(?: (?:--stat|--name-only|--name-status|--cached|--staged|--no-color|--no-ext-diff))*",
    r"git log(?: (?:--oneline|--no-decorate|--no-color|-n [0-9]+|-[0-9]+))*",
)


def eligible(command):
    return isinstance(command, str) and any(re.fullmatch(pattern, command) for pattern in SAFE)


def main(rtk):
    raw = sys.stdin.buffer.read()
    try:
        data = json.loads(raw)
        if not eligible(data["tool_input"]["command"]):
            return
        result = subprocess.run([rtk, "hook", "codex"], input=raw,
                                stdout=subprocess.PIPE, stderr=subprocess.DEVNULL,
                                timeout=5, check=True)
        sys.stdout.buffer.write(result.stdout)
    except (ValueError, KeyError, TypeError, OSError, subprocess.SubprocessError):
        # Fail open to the original command; do not synthesize an approval.
        return


if __name__ == "__main__":
    main(sys.argv[1])
