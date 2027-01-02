"""Turn Nix's public relay manifest and the checked-out Git event into one plan."""

from __future__ import annotations

from collections.abc import Iterable, Sequence
from dataclasses import dataclass
import json
import os
from pathlib import Path
import re
import subprocess
import sys
from typing import Any, Literal, cast

Tier = Literal["t0", "t1", "t2", "t3"]
Trust = Literal["public", "private-relay"]
SupplyKind = Literal["check", "artifact", "image"]

VALID_TIERS: frozenset[str] = frozenset({"t0", "t1", "t2", "t3"})
VALID_TRUSTS: frozenset[str] = frozenset({"public", "private-relay"})


@dataclass(frozen=True)
class CheckMeta:
    tier: Tier
    trust: Trust
    paths: tuple[str, ...]
    kvm: bool
    caches: tuple[str, ...]


@dataclass(frozen=True)
class ArtifactMeta:
    paths: tuple[str, ...]
    caches: tuple[str, ...]


@dataclass(frozen=True)
class WorkloadSpec:
    name: str
    image: str
    guest: str
    check: str


@dataclass(frozen=True)
class RelayManifest:
    scopes: dict[str, frozenset[str]]
    checks: dict[str, CheckMeta]
    full_paths: tuple[str, ...]
    artifacts: dict[str, ArtifactMeta]
    image_paths: tuple[str, ...]
    workloads: tuple[WorkloadSpec, ...]


@dataclass(frozen=True)
class FleetScope:
    kind: Literal["fleet"] = "fleet"


@dataclass(frozen=True)
class DocsScope:
    kind: Literal["docs"] = "docs"


@dataclass(frozen=True)
class HostScope:
    host: str
    allowed_checks: frozenset[str]
    kind: Literal["host"] = "host"


Scope = FleetScope | DocsScope | HostScope


def _parse_tier(value: Any, name: str) -> Tier:
    if not isinstance(value, str) or value not in VALID_TIERS:
        raise ValueError(f"Invalid tier for check {name!r}: {value!r}")
    return cast(Tier, value)


def _parse_trust(value: Any, name: str) -> Trust:
    if not isinstance(value, str) or value not in VALID_TRUSTS:
        raise ValueError(f"Invalid trust for check {name!r}: {value!r}")
    return cast(Trust, value)


def parse_manifest(raw: dict[str, Any]) -> RelayManifest:
    scopes = {
        str(host): frozenset(str(check) for check in checks)
        for host, checks in raw["scopes"].items()
    }
    checks = {
        str(name): CheckMeta(
            tier=_parse_tier(meta["tier"], name),
            trust=_parse_trust(meta["trust"], name),
            paths=tuple(str(p) for p in meta["paths"]),
            kvm=bool(meta["kvm"]),
            caches=tuple(str(c) for c in meta["caches"]),
        )
        for name, meta in raw["checks"].items()
    }
    artifacts = {
        str(name): ArtifactMeta(
            paths=tuple(str(p) for p in meta["paths"]),
            caches=tuple(str(c) for c in meta["caches"]),
        )
        for name, meta in raw["artifacts"].items()
    }
    workloads = tuple(
        WorkloadSpec(
            name=str(w["name"]),
            image=str(w["image"]),
            guest=str(w["guest"]),
            check=str(w["check"]),
        )
        for w in raw["workloads"]
    )
    return RelayManifest(
        scopes=scopes,
        checks=checks,
        full_paths=tuple(str(p) for p in raw["fullPaths"]),
        artifacts=artifacts,
        image_paths=tuple(str(p) for p in raw["imagePaths"]),
        workloads=workloads,
    )


def changed_paths(event: str, before: str) -> list[str] | None:
    if event == "schedule":
        return None
    base = "HEAD^1"
    if event == "push":
        if not re.fullmatch("[0-9a-f]{40}", before) or before == "0" * 40:
            return None
        base = before
    diff = subprocess.run(
        ["git", "diff", "--name-only", "--no-renames", "-z", base, "HEAD"],
        stdout=subprocess.PIPE,
    )
    if diff.returncode:
        print("No diff base available, running all public checks", file=sys.stderr)
        return None
    return diff.stdout.decode(errors="surrogateescape").split("\0")[:-1]


def pr_scope(paths: Sequence[str] | None, scopes: dict[str, frozenset[str]]) -> Scope:
    if not paths:
        return FleetScope()
    if all(
        p in {"README.md", "AGENTS.md"} or (p.startswith("docs/") and p.endswith(".md"))
        for p in paths
    ):
        return DocsScope()
    for host, allowed in scopes.items():
        prefix = f"modules/hosts/{host}/"
        if all(p.startswith(prefix) for p in paths):
            relative = {p.removeprefix(prefix) for p in paths}
            if any(p.split("/")[-1] == "meta.nix" for p in relative):
                return FleetScope()
            if host == "neko7" and relative & {
                "system/kernel-producer.nix",
                "system/nix-builder.nix",
            }:
                return FleetScope()
            return HostScope(host=host, allowed_checks=allowed)
    return FleetScope()


def matches(paths: Sequence[str] | None, triggers: Iterable[str]) -> bool:
    if not paths:
        return False
    return any(
        path == trigger or (trigger.endswith("/") and path.startswith(trigger))
        for trigger in triggers
        for path in paths
    )


def plan(
    manifest: dict[str, Any],
    rev: str,
    event: str,
    paths: Sequence[str] | None,
    full_supply_chain: bool = False,
) -> dict[str, Any]:
    parsed = parse_manifest(manifest)
    scope: Scope = pr_scope(paths, parsed.scopes) if event == "pull_request" else FleetScope()
    docs = isinstance(scope, DocsScope)
    suffix = f"-{scope.host}" if isinstance(scope, HostScope) else ""
    full = (
        event == "schedule"
        or (event == "workflow_dispatch" and full_supply_chain)
        or paths is None
        or matches(paths, parsed.full_paths)
    )
    caches: set[str] = set()
    daemons: list[str] = []
    vms: list[str] = []
    supply: list[dict[str, Any]] = []
    public = {
        name: meta for name, meta in parsed.checks.items() if meta.trust == "public"
    }

    def add(
        name: str,
        kind: SupplyKind,
        meta_caches: tuple[str, ...],
        target: str,
        **extra: Any,
    ) -> None:
        caches.update(meta_caches)
        supply.append({
            "name": name,
            "kind": kind,
            "target": target,
            "caches": " ".join(sorted(set(meta_caches))),
            **extra,
        })

    for name, meta in sorted(public.items()):
        if docs and name != "docs":
            continue
        if meta.tier == "t3":
            if full or matches(paths, meta.paths):
                add(name, "check", meta.caches, f"checks.x86_64-linux.{name}", kvm=meta.kvm)
            continue
        if isinstance(scope, HostScope) and name not in scope.allowed_checks:
            continue
        if meta.tier == "t2":
            if isinstance(scope, HostScope) and meta.paths and not matches(paths, meta.paths):
                continue
            (vms if meta.kvm else daemons).append(name)
        caches.update(meta.caches)

    for name, artifact in sorted(parsed.artifacts.items()):
        if not docs and (full or matches(paths, artifact.paths)):
            add(name, "artifact", artifact.caches, f"packages.x86_64-linux.{name}")
    if not docs and (full or matches(paths, parsed.image_paths)):
        for workload in parsed.workloads:
            meta = public[workload.check]
            add(
                workload.name,
                "image",
                meta.caches,
                f"packages.x86_64-linux.{workload.image}",
                guest=workload.guest,
                check=workload.check,
                kvm=True,
            )
    return {
        "rev": rev,
        "t0_checks": "docs" if docs else "validation.tiers.t0" + suffix,
        "t1_checks": "" if docs else "validation.tiers.t1" + suffix,
        "t2_daemon_checks": " ".join(daemons),
        "t2_vm_matrix": vms,
        "t3_matrix": supply,
        "caches": " ".join(sorted(caches)),
    }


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
