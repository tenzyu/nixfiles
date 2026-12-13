# NixOS 26.11 upgrade

The release train is NixOS 26.11, Home Manager release-26.11 and
Catppuccin release-26.11. Independent upstream pins (including unstable,
OpenCode, SplitCast and the signed llm-agents package set) are not release
branches and are not implicitly advanced by this migration.

Both system and Home Manager state versions are deliberately set to 26.11
for neko5, neko6 and neko7, and for the independently built game containers,
workload images and SplitCast runtime. Existing test fixtures exercising older
state versions remain valid.

## Persistent state boundaries

- Immich remains on PostgreSQL 17 and its existing data directory. Before
  replacing an existing guest, inspect its PostgreSQL package and PG_VERSION,
  verify the database backup and restore process, and compare its service
  identity, mounts and persistent roots. Do not initialize a new cluster or
  assume a generation rollback reverses a database migration.
- Firefox keeps its explicitly configured XDG profile path. Do not move user
  data during a generation activation. Compare the configured Zsh history,
  application environment, Minecraft world mount and user/service identities.
- The new NixOS release changes systemd-boot entry names. Preserve a bootable
  previous generation and make sure a console is available before switching
  neko7. Do not simultaneously activate multiple hosts or retire the previous
  generation until host acceptance is complete.

## Acceptance

Use the repository's [native validation gates](ci-validation.md), including
host-policy, framework, desktop-mime and the workload integration tests.
Build the intended host's toplevel without activation first. On each host,
record the existing generation and verify the new release and state version
before activation; test SSH/Tailnet and remote builds on neko7, WSL on neko6,
and Jay, osu! import, display, sound and input on neko5. Roll back the host
generation on a failure; recover mutable data independently from backup if
necessary.

Upstream: [NixOS release notes](https://nixos.org/manual/nixos/stable/release-notes),
[Home Manager 26.11 release notes](https://nix-community.github.io/home-manager/release-notes/rl-2611.html).
