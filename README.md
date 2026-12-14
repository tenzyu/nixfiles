# nixfiles

Personal NixOS and Home Manager configuration. The develop branch defines the current supported configuration; operate from that checkout. Prior versions are available through Git history, not parallel configuration or migration guides.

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
| `modules/10-foundations/` | Shared policy and check derivations |
| `modules/40-workloads/` | Independent workload releases |
| `modules/50-features/` | Native feature implementations |
| `modules/60-integrations/` | Conditional cross-feature effects |
| `modules/_internal/`, `lib/` | Native deferred modules, managed-user selection and pure values |
| `tests/` | Framework and workload regression fixtures |

## Documentation

Use [documentation](docs/README.md) for operations and design, [roadmap](ROADMAP.md) for unresolved acceptance, and [AGENTS.md](AGENTS.md) for contribution rules.

Builds do not activate services. Obtain approval before switching hosts or changing persistent data, credentials, or network exposure.
