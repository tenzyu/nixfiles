"""Select checks from the merge result, including both sides of renames."""
import os
import subprocess
import sys
from typing import NamedTuple


class Plan(NamedTuple):
    checks: str
    integrations: bool
    hosts: str


FULL = Plan("validation", True, "neko5 neko7")


def plan(paths):
    if not paths:
        return FULL
    if all(p in {"README.md", "AGENTS.md"} or
           (p.startswith("docs/") and p.endswith(".md")) for p in paths):
        return Plan("docs", False, "")
    if all(p.startswith("modules/checks/_framework/") for p in paths):
        return Plan("framework composition-diagnostics formatting docs", False, "")

    # Topology and builder inputs cross host boundaries. Never infer isolation
    # from the absence of edges in a static dependency graph.
    for host in ("neko5", "neko7"):
        prefix = f"modules/hosts/{host}/"
        if not all(p.startswith(prefix) for p in paths):
            continue
        relative = {p.removeprefix(prefix) for p in paths}
        names = {p.rsplit("/", 1)[-1] for p in relative}
        if "meta.nix" in names or (host == "neko7" and relative & {
            "system/kernel-producer.nix", "system/nix-builder.nix"
        }):
            return FULL
        storage = host == "neko5" and bool(names & {"disk.nix", "preservation.nix"})
        return Plan(f"validation.{host}", storage, host)
    return FULL


if __name__ == "__main__":
    event = sys.argv[1]
    selection = FULL
    if event == "pull_request":
        diff = subprocess.check_output(["git", "diff", "--name-only", "--no-renames", "-z", "HEAD^1", "HEAD"])
        selection = plan(diff.decode(errors="surrogateescape").split("\0")[:-1])
    elif (event == "push" and os.getenv("GITHUB_REF") == "refs/heads/main"
          and os.getenv("GITHUB_REPOSITORY") == "tenzyu/nixfiles"):
        selection = FULL._replace(checks="validation.standard")
    print(f"checks={selection.checks}")
    print(f"integrations={str(selection.integrations).lower()}")
    print(f"hosts={selection.hosts}")
