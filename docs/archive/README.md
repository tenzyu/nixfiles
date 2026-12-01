# Archive of historical evidence

The repository retains the historical files at [pre-cleanup main 050bd373eaa2](https://github.com/tenzyu/nixfiles/tree/050bd373eaa20e65134b33d79888d77c784a9371). The links use an immutable Git revision. The current repository does not duplicate the inactive code. These documents are historical records, not current instructions.

| Historical material | Archived source |
| --- | --- |
| Previous docs paths and redirects | [docs at the archived revision](https://github.com/tenzyu/nixfiles/tree/050bd373eaa20e65134b33d79888d77c784a9371/docs) |
| Invariant safety decision and original test evidence | [ADR-0002](https://github.com/tenzyu/nixfiles/blob/050bd373eaa20e65134b33d79888d77c784a9371/docs/adr/0002-invariant-safety.md) |
| Game server research and first /srv cutover | [research](https://github.com/tenzyu/nixfiles/blob/050bd373eaa20e65134b33d79888d77c784a9371/docs/adr/0002-game-server-research.md) · [cutover](https://github.com/tenzyu/nixfiles/blob/050bd373eaa20e65134b33d79888d77c784a9371/docs/cookbook/game-server-srv-migration.md) |
| HOME authority research | [research](https://github.com/tenzyu/nixfiles/blob/050bd373eaa20e65134b33d79888d77c784a9371/docs/adr/0002-home-migration-research.md) |
| Historical neko5 Hyprland experiments | [osu-performance](https://github.com/tenzyu/nixfiles/tree/050bd373eaa20e65134b33d79888d77c784a9371/scripts/osu-performance) · [Jay presentation evidence](https://github.com/tenzyu/nixfiles/blob/050bd373eaa20e65134b33d79888d77c784a9371/docs/research/neko5-presentation-log.md) |
| Superseded agent memory experiments | [retrieval study](https://github.com/tenzyu/nixfiles/blob/050bd373eaa20e65134b33d79888d77c784a9371/docs/memory/retrieval-evaluation.md) · [update log](https://github.com/tenzyu/nixfiles/blob/050bd373eaa20e65134b33d79888d77c784a9371/docs/memory/log.md) · [manifest](https://github.com/tenzyu/nixfiles/blob/050bd373eaa20e65134b33d79888d77c784a9371/docs/memory/provenance.json) |
| Prior framework CLI and trace | [framework-cli](https://github.com/tenzyu/nixfiles/tree/050bd373eaa20e65134b33d79888d77c784a9371/tools/framework-cli) |
| Rust safety experiment | [adr02-rust](https://github.com/tenzyu/nixfiles/tree/050bd373eaa20e65134b33d79888d77c784a9371/tools/adr02-rust) |
| Former Nix GC interface | [assets/nix-store-clean](https://github.com/tenzyu/nixfiles/tree/050bd373eaa20e65134b33d79888d77c784a9371/assets/nix-store-clean) |
| Former CI machinery | [workflow](https://github.com/tenzyu/nixfiles/blob/050bd373eaa20e65134b33d79888d77c784a9371/.github/workflows/nix-validation.yml) · [scripts/ci](https://github.com/tenzyu/nixfiles/tree/050bd373eaa20e65134b33d79888d77c784a9371/scripts/ci) |
| Former desktop migration comparisons | [scripts/desktop](https://github.com/tenzyu/nixfiles/tree/050bd373eaa20e65134b33d79888d77c784a9371/scripts/desktop) |

Use [documentation](../README.md) for current procedures. Historical evidence does not establish live host state.

## Documentation consolidation, 2026-12-01

[Previous documentation tree](https://github.com/tenzyu/nixfiles/tree/12f85998d7e3a579702536ffcf441bd750f34060/docs) preserves superseded reference pages and observations. The [host inventory](https://github.com/tenzyu/nixfiles/blob/12f85998d7e3a579702536ffcf441bd750f34060/docs/memory/host-state.md), [feature reference](https://github.com/tenzyu/nixfiles/blob/12f85998d7e3a579702536ffcf441bd750f34060/docs/memory/feature-options.md), and [T3 verification receipt](https://github.com/tenzyu/nixfiles/blob/12f85998d7e3a579702536ffcf441bd750f34060/docs/cookbook/t3code-2026-11-18.md) are historical, not current instructions.

## Superseded material

The [previous documentation tree](https://github.com/tenzyu/nixfiles/tree/de67affef86f8556604a1085aba4c092ce5686a5/docs) retains the earlier organization and dated observations.

- [Flestr snapshot review](https://github.com/tenzyu/nixfiles/blob/de67affef86f8556604a1085aba4c092ce5686a5/docs/cookbook/flestr-ingress.md): static analysis of v0.4.2, not current transport documentation.
- [Previous compute platform design](https://github.com/tenzyu/nixfiles/blob/de67affef86f8556604a1085aba4c092ce5686a5/docs/cookbook/compute-platform-design.md) and [workload design](https://github.com/tenzyu/nixfiles/blob/de67affef86f8556604a1085aba4c092ce5686a5/docs/cookbook/compute-workload-design.md): consolidated into [compute architecture](../cookbook/compute-host-design.md).
- [MCP observations](https://github.com/tenzyu/nixfiles/blob/de67affef86f8556604a1085aba4c092ce5686a5/docs/cookbook/neko7-mcp.md), [HOME rollout refusals](https://github.com/tenzyu/nixfiles/blob/de67affef86f8556604a1085aba4c092ce5686a5/docs/cookbook/home-migration-rollout.md), and [OpenCode resource observations](https://github.com/tenzyu/nixfiles/blob/de67affef86f8556604a1085aba4c092ce5686a5/docs/cookbook/opencode-neko7-migration.md): historical, not live status.
