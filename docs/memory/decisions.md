# Configuration decisions

## Configuration and state

- Preserve the explicit typed feature interface and native NixOS/Home Manager merging. See [architecture](architecture.md) and [ADR-0001](../adr/0001-canonical-feature-semantics.md).
- Prefer native application settings and on-demand inspection. Do not enforce a global HOME layout or migrate data for naming alone. The custom migration engine and its activation hooks are retired; preserve native routes and use explicit, reviewed recovery when necessary. See [ADR-0003](../adr/0003-home-layout-reuse-first.md) and [HOME recovery](../cookbook/home-migration-rollout.md).
- NixOS and Home Manager state compatibility targets are 26.11 for the configured hosts, workload images, and game containers. The Immich guest retains PostgreSQL 17 explicitly; do not start a new database cluster or run a major-version migration as part of a host switch. See [26.11 upgrade](../cookbook/nixos-26.11-upgrade.md).
- Preserve ambiguous copies and journal state. A generation rollback does not reverse data movement or application schema changes.
- Use native Nix GC. Do not add another reachability or generation-pruning system. See [store maintenance](../cookbook/nix-store-clean.md).

## Services and access

- Keep one writer per persistent application database. The unselected OpenCode service requires a separate migration and recovery plan. See [OpenCode migration](../cookbook/opencode-neko7-migration.md).
- Preserve Minecraft's existing world, service identity, lifecycle lock, and uncertain-job guard. A failed backup after stop must not automatically restart the service. See [Minecraft backup](../cookbook/minecraft-backup/README.md).
- Keep credentials outside Git and the Nix store. Preserve Tailscale identity. A provider flag does not prove provisioning. See [secrets](../cookbook/secrets-and-tailscale.md).
- Do not expose neko7 through its public uplink. Use authenticated Tailnet access or the approved Cloudflare private CIDR route for MCP. Never use Funnel or a public origin. See [MCP](../cookbook/neko7-mcp.md).

## Application boundaries

- SplitCast owns capture, encoding, transport and product acceptance upstream. nixfiles consumes its pinned artifacts. See [consumer](../cookbook/splitcast-consumer.md).
- Preserve Jay Direct Scanout and scoped osu! audio policy. Compositor counters do not prove physical latency. See [desktop](../cookbook/neko5-desktop.md).
- Parsec owns existing saved settings and controller mappings. Never seed or rewrite them during activation. See [Parsec settings](../cookbook/parsec.md).
- Keep safety operations and tests with actual consumers. Do not create speculative cross-language APIs or reintroduce an automatic HOME migration engine.

[Historical decisions and receipts](https://github.com/tenzyu/nixfiles/blob/12f85998d7e3a579702536ffcf441bd750f34060/docs/memory/decisions.md) retain the detailed prior evidence. [Roadmap](../../ROADMAP.md) tracks outstanding acceptance.
