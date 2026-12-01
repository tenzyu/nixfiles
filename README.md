# nixfiles

Personal NixOS and Home Manager configuration.

| Host | Purpose | Configuration |
| --- | --- | --- |
| neko5 | Jay desktop and osu!lazer | [neko5](modules/00-hosts/neko5/configuration.nix) |
| neko6 | NixOS-WSL workstation | [neko6](modules/00-hosts/neko6/configuration.nix) |
| neko7 | Remote builds, development and services | [neko7](modules/00-hosts/neko7/configuration.nix) |

Host declarations select features. NixOS and Home Manager own option evaluation. Source does not establish which generation is running.

## Inspect and verify

```sh
nix flake show
nix eval --raw .#nixosConfigurations.neko7.config.system.build.toplevel.drvPath
nix build -L --no-link .#checks.x86_64-linux.validation
```

| Path | Responsibility |
| --- | --- |
| `modules/00-hosts/` | Host and user selections |
| `modules/10-foundations/` | Shared system and flake policy |
| `modules/40-workloads/` | Independent workload releases |
| `modules/50-features/` | Native feature implementations |
| `modules/60-integrations/` | Conditional cross-feature effects |
| `modules/_internal/` | Typed configuration projection and pure values |
| `tools/` | Operator commands and private helpers |
| `tests/` | Check registration and regression fixtures |

## Documentation

Use [documentation](docs/README.md) for operations and design, [roadmap](ROADMAP.md) for unresolved acceptance, and [AGENTS.md](AGENTS.md) for contribution rules.

Builds do not activate services. Obtain approval before switching hosts or changing persistent data, credentials, or network exposure.
