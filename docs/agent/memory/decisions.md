# Configuration decisions

## Configuration and state

- Preserve evaluated host and workload state compatibility targets and Immich's declared guest PostgreSQL major version. Never initialize clusters or migrate major versions during host switches.
- Preserve ambiguous copies and mutable state. Generation rollback cannot undo data moves or schema changes.
- Use native Nix GC exclusively for reachability and generation pruning. See [store maintenance](../../human/cookbook/nix-store-clean.md).

## Services and access

- Allow one writer per persistent application database. See [optional OpenCode service](../../human/cookbook/opencode-service.md).
- Preserve Minecraft's world, service identity, lifecycle lock and uncertain-job guard. Never auto-restart after post-stop backup failure. See [Minecraft backup](../../human/cookbook/minecraft-backup/README.md).
- Keep credentials outside Git and the Nix store. Preserve Tailscale identity. Provider flags cannot prove provisioning. See [secrets](../../human/cookbook/secrets-and-tailscale.md).
- Never expose neko7 through its public uplink. Require authenticated Tailnet access or MCP's approved Cloudflare private CIDR route. Ban Funnel and public origins. See [MCP](../../human/cookbook/neko7-mcp.md).

## Application boundaries

- SplitCast owns capture, encoding, transport and acceptance. nixfiles consumes pinned artifacts. See [consumer](../playbooks/splitcast-consumer.md).
- Preserve Jay Direct Scanout and scoped osu! audio policy. Compositor counters cannot prove physical latency. See [desktop](../../human/cookbook/neko5-desktop.md).
- Parsec owns saved settings and controller mappings. Activation must never seed or rewrite them. See [Parsec settings](../../human/cookbook/parsec.md).
- Keep safety operations and tests with consumers. Use native lifecycle owners. Prohibit speculative cross-language APIs and automatic HOME relocation.
- Require the system-managed Codex RTK hook. Prohibit per-home trust enrollment and hook-trust bypass. See [T3 Codex](../../human/cookbook/t3code-neko7.md#codex-rtk-hook).
