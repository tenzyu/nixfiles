# ADR-0001. Canonical feature selection semantics

Flake-parts host and standalone entries import native deferred modules into NixOS and Home Manager. Only the managed-user selection crosses into the embedded Home Manager fixpoint. See [the current materializer](../../modules/_internal/configurations/materializers/home-manager.nix) and [architecture](../memory/architecture.md).

## Decision

**Managed-user selection values are `null | false | true`, not an implicit boolean.** At the NixOS-to-embedded-HM boundary:

| User selection | Projected HM definition | Other target definition | Effective result |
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

Host and standalone configuration modules are deferred; native priorities are retained until their actual target fixpoint. The managed-user selection is resolved in NixOS before projection, and its resulting non-null boolean becomes a regular Home Manager definition.

For embedded Home Manager, the NixOS user option is itself a selection (`null | false | true`). Native NixOS priorities resolve this selection before projection. Only non-null selections become regular-priority definitions in Home Manager. Explicit native `false` disables an unselected default-on feature; `mkForce null` restores delegation to Home Manager defaults. Home Manager's effective feature option remains boolean and its native priorities and conflicts apply. There is no parallel seed snapshot or reconstruction of the selection from an effective boolean.

## Feature dependencies and provenance

The current source defines an optional soft default for `gaming-core`. `steam` adds `gaming-core.enable = lib.mkDefault true` in both module systems. This does **not** prove a mandatory runtime dependency. If evidence establishes a hard requirement, validate it with a feature-local assertion rather than a new runtime registry or hard-coded host list.

`definitionsWithLocations` reports only winning definitions after native priority filtering, with `mkOverride` wrappers removed. `highestPrio` exposes the surviving priority group, not individual lost definitions or a complete dependency graph. Source scans are best-effort location hints, not evaluation evidence. Use the native operator's evaluated source locations for provenance.

## Verification

Run the framework and host-policy checks. They exercise null, explicit booleans, native priorities and conflicts, enabled-user filtering, separate NixOS/HM scopes, soft feature dependencies, and package-policy isolation. Interactive completion and live activation are independent checks.
