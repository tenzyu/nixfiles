# Configuration decisions

## Configuration and state

- Preserve the explicit typed feature interface and native NixOS/Home Manager merging. See [architecture](architecture.md) and [ADR-0001](../adr/0001-canonical-feature-semantics.md).
- Prefer native application settings and on-demand inspection; no global HOME authority or automatic moves. See [native HOME settings](../adr/0003-home-layout-reuse-first.md).
- State compatibility targets belong to the evaluated host and workload configurations. Preserve them and the Immich guest's declared PostgreSQL major version; do not start a new database cluster or run a major-version migration as part of a host switch.
- Preserve ambiguous copies and mutable state. A generation rollback does not reverse data movement or application schema changes.
- Use native Nix GC. Do not add another reachability or generation-pruning system. See [store maintenance](../cookbook/nix-store-clean.md).

## Services and access

- Keep one writer per persistent application database. See [optional OpenCode service](../cookbook/opencode-service.md).
- Preserve Minecraft's existing world, service identity, lifecycle lock, and uncertain-job guard. A failed backup after stop must not automatically restart the service. See [Minecraft backup](../cookbook/minecraft-backup/README.md).
- Keep credentials outside Git and the Nix store. Preserve Tailscale identity. A provider flag does not prove provisioning. See [secrets](../cookbook/secrets-and-tailscale.md).
- Do not expose neko7 through its public uplink. Use authenticated Tailnet access or the approved Cloudflare private CIDR route for MCP. Never use Funnel or a public origin. See [MCP](../cookbook/neko7-mcp.md).

## Application boundaries

- SplitCast owns capture, encoding, transport and product acceptance upstream. nixfiles consumes its pinned artifacts. See [consumer](../cookbook/splitcast-consumer.md).
- Preserve Jay Direct Scanout and scoped osu! audio policy. Compositor counters do not prove physical latency. See [desktop](../cookbook/neko5-desktop.md).
- Parsec owns existing saved settings and controller mappings. Never seed or rewrite them during activation. See [Parsec settings](../cookbook/parsec.md).
- Keep safety operations and tests with actual consumers. Use native lifecycle owners; do not add speculative cross-language APIs or automatic HOME relocation.
- Keep the Codex RTK integration on the system-managed hook. Do not use per-home trust enrollment or hook-trust bypass. See [T3 Codex](../cookbook/t3code-neko7.md#codex-rtk-hook).

[Roadmap](../../ROADMAP.md) tracks outstanding acceptance.
