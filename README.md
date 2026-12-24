# nixfiles

Personal NixOS and Home Manager configuration.

| Host | Purpose | Configuration |
| --- | --- | --- |
| neko5 | Jay desktop and osu!lazer | [neko5](modules/00-hosts/neko5/configuration.nix) |
| neko6 | NixOS-WSL workstation | [neko6](modules/00-hosts/neko6/configuration.nix) |
| neko7 | Remote builds, development and services | [neko7](modules/00-hosts/neko7/configuration.nix) |

Host declarations select features. NixOS and Home Manager own option evaluation. Source does not establish which generation is running.

[Inspect the evaluated configuration](docs/cookbook/inspect.md) or [run checks](docs/cookbook/ci-validation.md).

## Documentation

Use [documentation](docs/README.md) for operations and design, [roadmap](ROADMAP.md) for unresolved acceptance, and [AGENTS.md](AGENTS.md) for contribution rules.

Builds do not activate services. Obtain approval before switching hosts or changing persistent data, credentials, or network exposure.
