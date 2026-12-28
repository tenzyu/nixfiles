# Own configuration by the thing that can be retired

Accepted.

## Context

Adding a host, changing a package and retiring a desktop feature have different
lifetimes. A shared check that names a particular compositor, or a storage
module that knows every service, couples those changes. Directory order also
affects Nix list merges and the source locations exposed by the feature browser.

## Decision

Ask what would have to disappear for the declaration to become obsolete.

| Retired subject | Owner | Boundary |
| --- | --- | --- |
| Machine | [hosts](../../modules/hosts/) | Explicit selections, hardware, disks, peers, deployment and recovery |
| Capability | [features](../../modules/features/) | NixOS, Home Manager, state claims, adapters and feature-specific checks |
| Guest release | [workloads](../../modules/workloads/) | Guest configuration and image contract |
| Configured application | [features](../../modules/features/) | Package, plugins, theme, runtime tools and tests. Host and user modules select the result. |
| Package recipe | [pkgs](../../pkgs/) | Recipe and package test |
| Composition mechanism | [framework](../../modules/framework/) | Native module projection, discovery and output assembly |
| Cross-owner guarantee | [checks](../../modules/checks/) | Fleet, deployment and end-to-end contracts |

Keep simple features in one file. Group additional inputs under their named
owner. For an interaction, follow the setting being written. A Jay binding
belongs with Jay even when the command launches another program. Machine-only
adapters are imported by that machine. Keep unconditional discovery separate
from enablement. Preserve module priorities, disabled alternatives, origin
locations and the order of observable lists.

Use native Preservation groups next to their services. Derive the inventory
from evaluated declarations. The machine owns physical mounts, recovery and
account provisioning. A disabled service relinquishes its claim without
deleting stored data. Guest storage and host storage are separate contracts.

## Checks and startup requirements

The owner supplies [check placement](../cookbook/ci-validation.md) with the
derivation. Shared checks collect named host contracts without importing each
feature. A service that preserves a directory owns the [boot requirements](0004-neko5-system-state.md)
for individual credentials inside it. These checks do not add storage claims.

## Consequences

A new machine has one configuration entry point. A new package supplies a
recipe and a test before a consumer selects it. A removed feature takes its
own checks with it. Shared tests exercise the contract with controlled inputs
or evaluated selections. Keep explicit machine expectations where the machine
itself is under test. Moving a feature requires no CI path registration.
[Inspection tools](../../tools/inspection/) own the read-only queries and their checks. A Git revert restores declarations only. Follow the
[storage recovery procedure](0004-neko5-system-state.md) for persistent state.
