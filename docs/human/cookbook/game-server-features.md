# Individual game server features on neko7

Installing the CLI does not start a server. Disabling a game preserves its data. See [host selections](../../../modules/hosts/neko7/configuration.nix) and [Minecraft releases](workload-releases.md).

## Backups and recovery

For uncertain outcomes run `game diagnose minecraft`. Follow [lock-held recovery](minecraft-backup/README.md#diagnose-and-recover) before clearing a guard. Verify archive publication separately before resuming.

ARK and Rust remain disabled on neko7. Their guest units use `SIGINT` for shutdown. A successful systemd stop alone does not establish that each game flushed a restorable save. ARK archives `ShooterGame/Saved`. Rust's guest updater archives the configured identity under `server/`, while the host backup covers the `server/` subtree. Both guest updaters run their own backup and retention before SteamCMD. Reusing the Minecraft admission and publication code would require fixtures for each game's clean stop, archive contents and restore, plus coordination with the independent updater and retention paths. [ARK unit and updater](../../../modules/features/game-servers/ark.nix), [Rust unit and updater](../../../modules/features/game-servers/rust.nix), [host backup path](../../../modules/features/game-servers/game.sh)

## Review

Run [framework checks](../../agent/playbooks/ci-validation.md). Before a host switch, independently diff the evaluated container names, UID/GID, bind mounts, network identity, persistent roots, and systemd service names against the active generation. Do not wipe or re-create game-state directories. A rollback is the prior NixOS generation; it does not reverse any out-of-band SteamCMD game update.
