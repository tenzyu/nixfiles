"""Turn Nix's public relay manifest and the checked-out Git event into one plan."""

from __future__ import annotations

from collections.abc import Iterable, Sequence
from dataclasses import dataclass
import json, os, re, subprocess, sys
from pathlib import Path
from typing import Any, Literal, cast

Tier = Literal["t0", "t1", "t2", "t3"]
Trust = Literal["public", "private-relay"]
SupplyKind = Literal["check", "artifact", "image"]
TIERS, TRUSTS = frozenset({"t0", "t1", "t2", "t3"}), frozenset({"public", "private-relay"})
DOC_RE = re.compile(r"^(?:README\.md|AGENTS\.md|docs/.*\.md)\Z", re.S)
NEKO7_SHARED = frozenset({"system/kernel-producer.nix", "system/nix-builder.nix"})


@dataclass(frozen=True)
class CheckMeta:
    tier: Tier; trust: Trust; paths: tuple[str, ...]; kvm: bool; caches: tuple[str, ...]

@dataclass(frozen=True)
class RelayManifest:
    scopes: dict[str, frozenset[str]]
    checks: dict[str, CheckMeta]
    full_paths: tuple[str, ...]
    artifacts: dict[str, tuple[tuple[str, ...], tuple[str, ...]]]
    image_paths: tuple[str, ...]
    workloads: tuple[dict[str, str], ...]

@dataclass(frozen=True)
class FleetScope: kind: Literal["fleet"] = "fleet"
@dataclass(frozen=True)
class DocsScope: kind: Literal["docs"] = "docs"
@dataclass(frozen=True)
class HostScope:
    host: str; allowed_checks: frozenset[str]; kind: Literal["host"] = "host"

Scope = FleetScope | DocsScope | HostScope


def _require(value: Any, valid: frozenset[str], field: str, name: str) -> Any:
    if not isinstance(value, str) or value not in valid:
        raise ValueError(f"Invalid {field} for check {name!r}: {value!r}")
    return value


def parse_manifest(raw: dict[str, Any]) -> RelayManifest:
    return RelayManifest(
        scopes={h: frozenset(ns) for h, ns in raw["scopes"].items()},
        checks={
            str(n): CheckMeta(
                cast(Tier, _require(m["tier"], TIERS, "tier", n)),
                cast(Trust, _require(m["trust"], TRUSTS, "trust", n)),
                tuple(m["paths"]), bool(m["kvm"]), tuple(m["caches"]),
            )
            for n, m in raw["checks"].items()
        },
        full_paths=tuple(raw["fullPaths"]),
        artifacts={n: (tuple(a["paths"]), tuple(a["caches"])) for n, a in raw["artifacts"].items()},
        image_paths=tuple(raw["imagePaths"]),
        workloads=tuple(raw["workloads"]),
    )


def changed_paths(event: str, before: str) -> list[str] | None:
    base = {"schedule": None, "push": before if re.fullmatch(r"(?!0{40})[0-9a-f]{40}", before) else None}.get(event, "HEAD^1")
    if base is None:
        return None
    diff = subprocess.run(["git", "diff", "--name-only", "--no-renames", "-z", base, "HEAD"], stdout=subprocess.PIPE)
    if diff.returncode:
        print("No diff base available, running all public checks", file=sys.stderr)
        return None
    return diff.stdout.decode(errors="surrogateescape").split("\0")[:-1]


def pr_scope(paths: Sequence[str] | None, scopes: dict[str, frozenset[str]]) -> Scope:
    if not paths:
        return FleetScope()
    if all(DOC_RE.match(p) for p in paths):
        return DocsScope()
    for host, allowed in scopes.items():
        prefix = f"modules/hosts/{host}/"
        if all(p.startswith(prefix) for p in paths):
            rel = {p.removeprefix(prefix) for p in paths}
            if any(p.rsplit("/", 1)[-1] == "meta.nix" for p in rel) or (host == "neko7" and rel & NEKO7_SHARED):
                return FleetScope()
            return HostScope(host=host, allowed_checks=allowed)
    return FleetScope()


def matches(paths: Sequence[str] | None, triggers: Iterable[str]) -> bool:
    return bool(paths) and any(
        path == trigger or (trigger.endswith("/") and path.startswith(trigger))
        for trigger in triggers for path in paths
    )


def plan(
    manifest: dict[str, Any], rev: str, event: str, paths: Sequence[str] | None, full_supply_chain: bool = False,
) -> dict[str, Any]:
    parsed = parse_manifest(manifest)
    scope: Scope = pr_scope(paths, parsed.scopes) if event == "pull_request" else FleetScope()
    docs, host = isinstance(scope, DocsScope), scope if isinstance(scope, HostScope) else None
    suffix = f"-{host.host}" if host else ""
    full = event == "schedule" or (event == "workflow_dispatch" and full_supply_chain) or paths is None or matches(paths, parsed.full_paths)
    caches: set[str] = set()
    daemons, vms, supply = [], [], []
    public = {n: m for n, m in parsed.checks.items() if m.trust == "public"}

    def add(name: str, kind: SupplyKind, meta_caches: tuple[str, ...], target: str, **extra: Any) -> None:
        caches.update(meta_caches)
        supply.append({"name": name, "kind": kind, "target": target, "caches": " ".join(sorted(set(meta_caches))), **extra})

    for name, meta in sorted(public.items()):
        if docs and name != "docs":
            continue
        if meta.tier == "t3":
            if full or matches(paths, meta.paths):
                add(name, "check", meta.caches, f"checks.x86_64-linux.{name}", kvm=meta.kvm)
            continue
        if host and name not in host.allowed_checks:
            continue
        if meta.tier == "t2" and not (host and meta.paths and not matches(paths, meta.paths)):
            (vms if meta.kvm else daemons).append(name)
        caches.update(meta.caches)

    for name, (art_paths, art_caches) in sorted(parsed.artifacts.items()):
        if not docs and (full or matches(paths, art_paths)):
            add(name, "artifact", art_caches, f"packages.x86_64-linux.{name}")
    if not docs and (full or matches(paths, parsed.image_paths)):
        for w in parsed.workloads:
            add(w["name"], "image", public[w["check"]].caches, f"packages.x86_64-linux.{w['image']}", guest=w["guest"], check=w["check"], kvm=True)
    return {
        "rev": rev, "t0_checks": "docs" if docs else "validation.tiers.t0" + suffix,
        "t1_checks": "" if docs else "validation.tiers.t1" + suffix,
        "t2_daemon_checks": " ".join(daemons), "t2_vm_matrix": vms, "t3_matrix": supply, "caches": " ".join(sorted(caches)),
    }


if __name__ == "__main__":
    event, rev = os.environ["GITHUB_EVENT_NAME"], os.environ["GITHUB_SHA"]
    if rev != subprocess.check_output(["git", "rev-parse", "HEAD"], text=True).strip():
        sys.exit("Relay checkout differs from GITHUB_SHA")
    result = plan(json.load(sys.stdin), rev, event, changed_paths(event, os.getenv("BEFORE_SHA", "")), os.getenv("FULL_SUPPLY_CHAIN") == "true")
    Path("relay-plan.json").write_text(json.dumps(result, indent=2) + "\n")
    for key, value in result.items():
        text = json.dumps(value, separators=(",", ":")) if isinstance(value, list) else value
        if re.search(r"[\r\n]", text):
            sys.exit(f"Invalid multiline output for {key}")
        print(f"{key}={text}")
