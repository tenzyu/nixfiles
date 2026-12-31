"""Select checks from the merge result, including both sides of renames."""
import os
import subprocess
import sys


def plan(paths):
    code = [p for p in paths if not (p in {"README.md", "AGENTS.md"}
                                     or (p.startswith("docs/") and p.endswith(".md")))]
    if paths and not code:
        return "docs"
    if code and all(p.startswith("modules/checks/_framework/") for p in code):
        return "framework composition-diagnostics formatting docs"
    return "validation"


if __name__ == "__main__":
    paths = []
    if sys.argv[1] == "pull_request":
        diff = subprocess.check_output(["git", "diff", "--name-only", "--no-renames", "-z", "HEAD^1", "HEAD"])
        paths = diff.decode(errors="surrogateescape").split("\0")[:-1]
    checks = plan(paths)
    if (sys.argv[1] == "push" and os.getenv("GITHUB_REF") == "refs/heads/main"
            and os.getenv("GITHUB_REPOSITORY") == "tenzyu/nixfiles"):
        checks = "validation.standard"
    print(f"checks={checks}")
    print(f"integrations={str(checks in ('validation', 'validation.standard')).lower()}")
