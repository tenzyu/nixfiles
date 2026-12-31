"""Turn Nix's public relay manifest and the checked-out Git event into one plan."""
import json
import os
from pathlib import Path
import re
import subprocess
import sys


def changed_paths(event, before):
    if event == "schedule":
        return None
    base = "HEAD^1"
    if event == "push":
        if not re.fullmatch("[0-9a-f]{40}", before) or before == "0" * 40:
            return None
        base = before
    diff = subprocess.run(["git", "diff", "--name-only", "--no-renames", "-z", base, "HEAD"],
                          stdout=subprocess.PIPE)
    if diff.returncode:
        print("No diff base available, running all public checks", file=sys.stderr)
        return None
    return diff.stdout.decode(errors="surrogateescape").split("\0")[:-1]


def pr_scope(paths, scopes):
    if not paths:
        return None
    if all(p in {"README.md", "AGENTS.md"} or
           (p.startswith("docs/") and p.endswith(".md")) for p in paths):
        return "docs"
    for host in scopes:
        prefix = f"modules/hosts/{host}/"
        if all(p.startswith(prefix) for p in paths):
            relative = {p.removeprefix(prefix) for p in paths}
            if any(p.split("/")[-1] == "meta.nix" for p in relative):
                return None
            if host == "neko7" and relative & {"system/kernel-producer.nix", "system/nix-builder.nix"}:
                return None
            return host
    return None


def matches(paths, triggers):
    return any(path == trigger or (trigger.endswith("/") and path.startswith(trigger))
               for trigger in triggers for path in paths)


def plan(manifest, rev, event, paths, full_supply_chain=False):
    scopes = manifest["scopes"]
    scope = pr_scope(paths, scopes) if event == "pull_request" else None
    docs = scope == "docs"
    suffix = f"-{scope}" if scope in scopes else ""
    full = (event == "schedule" or (event == "workflow_dispatch" and full_supply_chain)
            or paths is None or matches(paths, manifest["fullPaths"]))
    caches, daemons, vms, supply = set(), [], [], []
    public = {name: meta for name, meta in manifest["checks"].items() if meta["trust"] == "public"}

    def add(name, kind, meta, target, **extra):
        caches.update(meta["caches"])
        supply.append(dict(name=name, kind=kind, target=target,
                           caches=" ".join(sorted(set(meta["caches"]))), **extra))

    for name, meta in sorted(public.items()):
        if docs and name != "docs":
            continue
        if meta["tier"] == "t3":
            if full or matches(paths, meta["paths"]):
                add(name, "check", meta, f"checks.x86_64-linux.{name}", kvm=meta["kvm"])
            continue
        if scope in scopes and name not in scopes[scope]:
            continue
        if meta["tier"] == "t2":
            if scope and meta["paths"] and not matches(paths, meta["paths"]):
                continue
            (vms if meta["kvm"] else daemons).append(name)
        caches.update(meta["caches"])

    for name, meta in sorted(manifest["artifacts"].items()):
        if not docs and (full or matches(paths, meta["paths"])):
            add(name, "artifact", meta, f"packages.x86_64-linux.{name}")
    if not docs and (full or matches(paths, manifest["imagePaths"])):
        for workload in manifest["workloads"]:
            meta = public[workload["check"]]
            add(workload["name"], "image", meta, f'packages.x86_64-linux.{workload["image"]}',
                guest=workload["guest"], check=workload["check"], kvm=True)
    return dict(rev=rev, t0_checks="docs" if docs else "validation.tiers.t0" + suffix,
                t1_checks="" if docs else "validation.tiers.t1" + suffix,
                t2_daemon_checks=" ".join(daemons), t2_vm_matrix=vms, t3_matrix=supply,
                caches=" ".join(sorted(caches)))


if __name__ == "__main__":
    event = os.environ["GITHUB_EVENT_NAME"]
    rev = os.environ["GITHUB_SHA"]
    if rev != subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip():
        sys.exit("Relay checkout differs from GITHUB_SHA")
    paths = changed_paths(event, os.getenv("BEFORE_SHA", ""))
    result = plan(json.load(sys.stdin), rev, event, paths, os.getenv("FULL_SUPPLY_CHAIN") == "true")
    Path("relay-plan.json").write_text(json.dumps(result, indent=2) + "\n")
    for key, value in result.items():
        if isinstance(value, list):
            value = json.dumps(value, separators=(",", ":"))
        if "\n" in value or "\r" in value:
            sys.exit(f"Invalid multiline output for {key}")
        print(f"{key}={value}")
