"""Select checks from the merge result, including both sides of renames."""
import os
import subprocess
import sys


def plan(paths):
    code = [p for p in paths if not (p in {"README.md", "AGENTS.md"}
                                     or (p.startswith("docs/") and p.endswith(".md")))]
    if paths and not code:
        return "docs", False, False
    if code and all(p.startswith("tests/framework/") for p in code):
        return "framework composition-diagnostics formatting docs", False, False
    mcp = compute = not code
    for path in code:
        if path.startswith(("modules/features/development/_neko7-mcp/",
                            "modules/features/development/neko7-mcp.",
                            "scripts/test-neko7-mcp", "scripts/measure-neko7-mcp",
                            "scripts/test-measure-neko7-mcp")):
            mcp = True
        elif path.startswith(("modules/workloads/", "modules/features/containers/",
                              "modules/features/game-servers/", "modules/checks/_compute-host/",
                              "modules/checks/compute-host.", ".github/workflows/compute-host.")):
            compute = True
        elif not path.startswith(("tests/framework/", "modules/hosts/neko5/", "modules/hosts/neko6/",
                                  "modules/features/desktop/", "modules/features/gaming/",
                                  "modules/features/development/herdr/",
                                  "scripts/desktop/", "scripts/kernel/",
                                  "tests/desktop/", "tests/hardware/", "modules/checks/preservation.nix", "assets/steam-gaming/",
                                  "tools/operator/", "pkgs/")):
            mcp = compute = True
    return "validation", mcp, compute


if __name__ == "__main__":
    paths = []
    if sys.argv[1] == "pull_request":
        diff = subprocess.check_output(["git", "diff", "--name-only", "--no-renames", "-z", "HEAD^1", "HEAD"])
        paths = diff.decode(errors="surrogateescape").split("\0")[:-1]
    checks, mcp, compute = plan(paths)
    if (sys.argv[1] == "push" and os.getenv("GITHUB_REF") == "refs/heads/main"
            and os.getenv("GITHUB_REPOSITORY") == "tenzyu/nixfiles"):
        checks = "validation.standard"
    print(f"checks={checks}")
    print(f"mcp={str(mcp).lower()}")
    print(f"compute={str(compute).lower()}")
