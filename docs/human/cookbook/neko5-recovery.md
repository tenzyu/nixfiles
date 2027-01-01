# Recover neko5 storage and identity

For kernel failures use the stock kernel. It shares the [normal mounts](../../agent/adr/0004-neko5-system-state.md#storage-and-boot). For storage or identity failures choose read-only rescue.

## Prepare offline recovery

Before any cutover,
prepare the declared state offline with writers stopped. Copy ownership,
ACLs and xattrs. Check the original machine ID and host fingerprints
against the restored backup. Provision `@persist/etc/login.yaml` with
the SOPS key `tenzyu-password` containing the encrypted login hash.
Test decryption with the host age identity. The host uses immutable
accounts. An unreadable or wrong hash can lock out local users even if
the initrd sees a nonempty file.

The separate [rescue system](../../../modules/features/ephemeral-btrfs/_rescue.nix)
uses the stock kernel and mounts the Btrfs top level read-only with log replay disabled.
Provision a separate root-only `rescue/password.hash` (0600, parent 0700)
on that volume. Keep the recovery credential offline. Select
`NixOS (neko5-rescue)` in the boot menu to inspect `/root/volume` without
starting desktop or network services. The rescue system has its own
initrd but still depends on the ESP and `@nix/store`.
Keep independent recovery media for failures of either.

The [disk configuration](../../../modules/hosts/neko5/system/disk.nix) limits
systemd-boot to the latest generation on the 487 MiB ESP. That generation
includes normal, stock-kernel recovery and read-only rescue entries.
The menu limit does not delete older Nix profiles or their store paths.

For an encrypted system-state archive, use a trusted recovery environment
and a private empty directory on a separate volume. Verify the archive
digest against the recorded copy, then run the following in that directory.

```sh
set -o pipefail
gpg --decrypt "$archive" | zstd -dc | tar --numeric-owner --acls --xattrs -xpf -
```

Inspect restored files before selectively restoring offline. The archive
uses paths relative to the archived root. It excludes home and the Nix store.
Never replay a saved random seed or start two copies of a network identity.
Keep a separate home backup and a way to rebuild or restore the store.

## Fresh installation on a blank replacement

Check the device, sector size and capacity first. Use disko only on a
verified blank disk. The creation hook snapshots the empty root.
Provision the credentials above, the declared state and the user's checkout
before running `nixos-install --root /mnt --flake .#neko5`. Confirm the
mounts under `/mnt` and keep recovery media until login works.

## Recover files on the installed SSD

Do not run disko on the installed disk. Boot `neko5-rescue` and inspect
the Btrfs top level at `/root/volume`. The retained `home/tenzyu`, `nix`,
`persist` and `scratch` belong to the previous layout. Leave them intact.
The current rescue entry still needs `rescue/password.hash`.

Copy missing files from `/root/volume/home/tenzyu` to separate storage.
Compare both versions offline with writers stopped. Check hidden paths,
symlinks and nested mounts against the target system's `etc/preservation.json`.
Confirm personal paths with the owner. Restore only selected data to
`@persist/home/tenzyu`, preserving numeric ownership, modes, ACLs and xattrs.
Omit generated configuration links from both native profiles and older Home Manager generations. The initrd requires a nonempty
`@persist/home/tenzyu/.nixfiles/flake.nix`.

If the root is empty, use independent installation media. Mount the current
layout under `/mnt`, including the ESP at `/mnt/boot`. With the reviewed
system available in the installer store, run
`nixos-install --root /mnt --system "$system" --no-root-passwd`.
Keep each store with its own database and matching boot entry.
Booting an old layout can diverge from current data.

## Identity and access

- For an existing installation, preseed the current machine ID once in
  the protected persistent tree. Validate its format and expected identity
  before Preservation can create an empty target. Use the
  [preseeded bind mount pattern](https://nix-community.github.io/preservation/examples.html)
  for `/etc/machine-id` with `inInitrd = true` and mode 0444. Suppress
  `systemd-machine-id-commit.service` only in this preseeded profile.
  Verify PID 1 and D-Bus agree after each boot. New machines need unique
  IDs. Never put the laptop ID in a VM image.
- Restore the host age key before account activation. Use an encrypted
  password hash with [sops-nix](https://github.com/Mic92/sops-nix),
  `neededForUsers = true` and `users.users.tenzyu.hashedPasswordFile`.
  Keep plaintext and literal hashes out of Nix expressions and the store.
  Rotate through the encrypted source. Local password edits on the disposable root
  disappear at reboot. Verify offline login and sudo with synthetic secrets.

Use `just boot` and reboot for mount or persistence changes. A generation
rollback selects code. It cannot restore mutable data.

## Inspect and reclaim state

Disabling a feature stops mounting its data. Neither boot nor `just store clean all` deletes it.

Run `just persist report` on neko5. A retained owner includes the generation number.
Keep rollback generations until their data is no longer needed. Older
Preservation generations without an inventory block cleanup. Once their
profiles are gone, the former owner may be unknown. Review the contents
and backups before confirming `just persist clean /persist/PATH` for one
exact `unclaimed` entry. The deletion is permanent.

## Verify after an update

After reboot, compare the selected and default entries in `bootctl list`
with the system profile and `/run/booted-system`. Check `systemctl --failed`,
`just persist report`, Wi-Fi, Tailscale, SSH, remote builds and local login.
Verify that a disposable file in each of `/` and `/tmp` survives a switch
and disappears after reboot. Check that the machine ID, SSH fingerprints
and declared home data survive both operations. An undeclared home file must disappear. Verify `findmnt -T /nix/store` and the other Btrfs mounts show Zstd.
