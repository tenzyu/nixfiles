# Documentation

## Change and inspect

| Task | Guide |
| --- | --- |
| Locate features, native options and generations | [Inspect](cookbook/inspect.md) |
| Choose agent context tools on neko7 | [Agent context](adr/0006-agent-context.md) |
| Change configuration | [Change a host](cookbook/change-host.md) |
| Verify locally and in CI | [Validation](cookbook/ci-validation.md) |
| Nix profiles and GC | [Just commands](cookbook/operator-interface.md), [store cleanup](cookbook/nix-store-clean.md) |
| Local packages and updates | [Local package lifecycle](cookbook/local-packages.md) |
| Builders and credentials | [Nix trust](cookbook/nix-trust-boundary.md), [secrets and Tailscale](cookbook/secrets-and-tailscale.md) |

## Operate

| Task | Guide |
| --- | --- |
| neko5 desktop, audio and latency | [Desktop](cookbook/neko5-desktop.md) |
| OBS capture | [Splitcast Zero](cookbook/splitcast-zero-obs.md) |
| neko7 remote execution | [MCP](cookbook/neko7-mcp.md) |
| Agent development | [T3 Code](cookbook/t3code-neko7.md), [OpenCode shells](cookbook/opencode-devshells.md), [Optional OpenCode service](cookbook/opencode-service.md) |
| Lab containers | [Compute host](cookbook/compute-host.md), [instances](cookbook/compute-instances.md), [dashboard and preview](cookbook/compute-platform-operations.md) |
| Independent application releases | [Workload releases](cookbook/workload-releases.md), [Splitcast consumer](cookbook/splitcast-consumer.md) |
| Games | [Game server features](cookbook/game-server-features.md), [Minecraft backup](cookbook/minecraft-backup/README.md), [service layout](cookbook/service-layout.md) |
| HOME and activation | [Native HOME settings](adr/0003-home-layout-reuse-first.md) |
| Parsec and guest hardware | [Parsec](cookbook/parsec.md), [QEMU guest](cookbook/qemu-guest.md) |

## Understand

- [Where a change belongs](adr/0005-configuration-ownership.md)
- [Configuration architecture](memory/architecture.md).
- [Jay Book native control-plane design](memory/jay-book-native-design.md).
- [neko5 system state, home and boot recovery](adr/0004-neko5-system-state.md).
- [neko5 capability paths and compatibility decisions](memory/neko5-capability-paths.md).
- [neko5 service lifecycle: GCR, portals, audio and receiver](memory/neko5-service-lifecycle.md).
- [Compute architecture](cookbook/compute-host-design.md).
- [Decisions](memory/decisions.md), [evidence criteria](memory/evidence.md), [ADRs](adr/).

Nix source defines settings. A dated receipt records what was observed. Neither proves what is running now.
