# Individual game server features on neko7

Check [host selections](../../modules/00-hosts/neko7/configuration.nix) and [evaluated effects](../../tests/framework/native-policy.nix). Installing the game CLI does not start a server. Disabling a game leaves its data on disk.

The Minecraft workload is built as `.#neko7-minecraft-system` and deployed via the native per-container Nix profile. See [workload releases](workload-releases.md).

## Backups and recovery

If a Minecraft operation has an unconfirmed outcome, run `game diagnose minecraft`. The command shows the admission guard, host and guest unit properties, and current jobs in each manager. Follow the lock-held recovery procedure before clearing a guard. Inspect archive publication separately before deciding whether to resume a stopped server. [Minecraft backup and recovery runbook](minecraft-backup/README.md#diagnose-and-recover)

ARK and Rust remain disabled on neko7. Their guest units use `SIGINT` for shutdown. A successful systemd stop alone does not establish that each game flushed a restorable save. ARK archives `ShooterGame/Saved`. Rust's guest updater archives the configured identity under `server/`, while the host backup covers the `server/` subtree. Both guest updaters run their own backup and retention before SteamCMD. Reusing the Minecraft admission and publication code would require fixtures for each game's clean stop, archive contents and restore, plus coordination with the independent updater and retention paths. [ARK unit and updater](../../modules/50-features/game-servers/ark.nix), [Rust unit and updater](../../modules/50-features/game-servers/rust.nix), [host backup path](../../modules/50-features/game-servers/_internal/game.sh)

## Review

Run [framework checks](ci-validation.md). Before a host switch, independently diff the evaluated container names, UID/GID, bind mounts, network identity, persistent roots, and systemd service names against the active generation. Do not wipe or re-create game-state directories. A rollback is the prior NixOS generation; it does not reverse any out-of-band SteamCMD game update.
