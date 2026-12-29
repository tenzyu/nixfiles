# Verify Minecraft backups

`just check game-backup-minecraft` runs [the backup fixtures](../../../modules/features/game-servers/_commands/minecraft-backup/tests/) with inert managers and an isolated restore directory.
The same packaged fixture can use the real `setpriv` by
building `(import ./modules/features/game-servers/_commands/minecraft-backup/tests/fixture.nix { inherit pkgs; root = fixturePath;
mockIdentity = false; }).runner` and running it in a private user and
mount namespace with UID/GID 0 and 27009 mapped and a fresh tmpfs at
`fixturePath`. It still uses inert managers.

Real host acceptance is **NOT RUN**. Obtain separate approval for a dated test of the native `sudo` wrapper, tmpfiles inode, installed guest manager's clean-stop properties, destination's local persistent filesystem, and absence of bypass writers. An unexpected unit state
or missing privilege or filesystem capability is a refusal. The fixtures
establish descriptor retention and syscall ordering, with no power-loss
claim.

See the [backup and recovery procedure](../../human/cookbook/minecraft-backup/README.md).
