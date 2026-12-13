# ADR-0001. Canonical feature selection semantics

The typed flake-parts host seed projects into native NixOS and Home Manager modules. See [the current materializer](../../modules/_internal/configurations/materializers/home-manager.nix) and [architecture](../memory/architecture.md).

## Decision

**Selection values are `null | false | true`, not an implicit boolean.** At a target NixOS/HM module boundary:

| Host selection | Target host definition | Other target definition | Effective result |
| --- | --- | --- | --- |
| `null` | absent | absent | `false` (`mkEnableOption` default) |
| `null` | absent | `mkDefault true` | `true` |
| `null` | absent | `mkDefault false` | `false` |
| `false` | regular `false` | `mkDefault true` | `false` |
| `true` | regular `true` | `mkDefault false` | `true` |
| `false` | regular `false` | regular `true` | Native conflict |
| `true` | regular `true` | regular `false` | Native conflict |
| `false` | regular `false` | `mkForce true` | `true` |
| `true` | regular `true` | `mkForce false` | `false` |

Seed-side `mkDefault` and `mkForce` wrappers are resolved by flake-parts **before** target projection. Projection does not carry their priority into the target evaluator. Native target priorities and conflict behavior remain authoritative.

For embedded Home Manager, retain the typed host user selection `selected` separately from the evaluated NixOS `local.users.<user>.features` boolean `effective`. For each feature:

```text
emit_definition := selected != null OR effective == true
emitted_value   := effective
```

This keeps positive user-option contributions, honors native NixOS user `mkForce` results, preserves explicit host `false`, and never turns an unselected native `false` into an HM definition. Home Manager receives a regular-priority definition. Its `mkForce` takes precedence, and a conflict at equal priority raises an error. The host authoring API, target option types, disabled-user filtering, and soft projection and assertion from user to system remain unchanged.

## Feature dependencies and provenance

The current source defines an optional soft default for `gaming-core`. `steam` adds `gaming-core.enable = lib.mkDefault true` in both module systems. This does **not** prove a mandatory runtime dependency. If evidence establishes a hard requirement, validate it with a feature-local assertion rather than a new runtime registry or hard-coded host list.

`definitionsWithLocations` reports only winning definitions after native priority filtering, with `mkOverride` wrappers removed. `highestPrio` exposes the surviving priority group, not individual lost definitions or a complete dependency graph. Source scans are best-effort location hints, not evaluation evidence. Use the native operator's evaluated source locations for provenance.

## Verification

Run the framework and host-policy checks. They exercise null, explicit booleans, native priorities and conflicts, enabled-user filtering, separate NixOS/HM scopes, soft feature dependencies, and package-policy isolation. Interactive completion and live activation are independent checks.
