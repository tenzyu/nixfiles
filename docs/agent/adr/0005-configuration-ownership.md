# Own configuration by the thing that can be retired

Accepted.

## Context

Naming a compositor in shared checks or every service in storage couples unrelated changes. Directory order affects Nix list merges and feature browser source locations.

## Decision

What would retire this declaration?

| Retired subject | Owner | Responsibilities |
| --- | --- | --- |
| Machine | [hosts](../../../modules/hosts/) | Selections, hardware, disks, peers, deployment, recovery |
| Capability | [features](../../../modules/features/) | NixOS, user profiles, state claims, adapters, checks |
| Independent operation | [operations](../../../modules/ops/) | Group scripts here when the operation can be run, tested and retired independently. Otherwise keep them with the owner they serve. |
| Guest release | [workloads](../../../modules/workloads/) | Guest configuration and image contract |
| Configured application | [features](../../../modules/features/) | Package, plugins, theme, runtime tools, tests. Hosts and users select it. |
| Package recipe | [pkgs](../../../public/pkgs/) | Recipe and test |
| Composition | [framework](../../../modules/framework/) | Native projection, discovery, output assembly |
| Shared guarantee | [checks](../../../modules/checks/) | Fleet, deployment, end-to-end contracts |

Keep simple features in one file and inputs beside owners. Jay owns bindings even for external commands. Scope machine-only adapters to their host. Discover host modules from the repository entry point. Preserve enablement, priorities, disabled alternatives, origins and observable list order.

Services own native Preservation groups. Evaluate them for inventory. Disabling releases claims without deleting data. Machines own physical mounts, recovery and account provisioning. Separate guest and host storage contracts.

Host modules supply the deployed Incus lock, preview gateway state and socket, D-Bus contract, Btrfs rescue and layout, USB policy, and UCSI recovery names. The neko7 profile also supplies its existing Headroom unit description. The reusable feature defaults use generic names. Keep the deployed names documented in the operator cookbooks when changing these options. `neko7-mcp`, `t3code-neko7`, and `hyprland-tenzyu` remain public feature names. The MCP provisioning paths and execution discovery environment variable remain part of their existing operator interfaces.

## Checks and startup requirements

Owners supply [check placement](../playbooks/ci-validation.md) with derivations. Shared checks collect named host contracts without feature imports. Services own credential [boot requirements](0004-neko5-system-state.md) inside preserved directories without extra storage claims.

## Consequences

Use one configuration entry point per machine and let discovery attach its system and home modules. Supply a recipe and test before package selection. Checks retire with features. Shared tests use controlled inputs or evaluated selections. Keep explicit machine expectations in machine tests. Moves need no CI path registration.

[Inspection tools](../../../modules/ops/inspection/) own read-only queries and checks. Git reverts restore declarations only. Follow the [storage recovery procedure](../../human/cookbook/neko5-recovery.md) for persistent state.
