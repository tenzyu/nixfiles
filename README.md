# nixfiles

Run configured applications directly with Nix. The [package guide](docs/human/cookbook/local-packages.md) covers shell use, flake inputs and host integration.

```sh
nix run .#fastfetch
nix shell .#neovim -c nvim
```

| Host | Purpose | Configuration |
| --- | --- | --- |
| neko5 | Jay desktop and osu!lazer | [neko5](modules/hosts/neko5/configuration.nix) |
| neko6 | NixOS-WSL workstation | [neko6](modules/hosts/neko6/configuration.nix) |
| neko7 | Remote builds, development and services | [neko7](modules/hosts/neko7/configuration.nix) |

[Operator cookbook](docs/human/README.md) · [Coding Agent playbooks](docs/agent/README.md) · [Contribution rules](AGENTS.md)

Builds do not activate services. Obtain approval before switching hosts or changing persistent data, credentials, or network exposure.
