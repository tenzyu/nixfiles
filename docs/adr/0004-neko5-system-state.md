# Keep neko5 system and home state on Btrfs with Preservation

The [neko5 host](../../modules/hosts/neko5/configuration.nix)
uses Preservation directly. The [inventory](../../modules/features/system/_preservation.nix) collects the native claims described in [ADR 0005](0005-configuration-ownership.md). The stock-kernel recovery variant shares
the same mounts. Use the offline rescue entry for mount or
identity failures.

## Build and test

On neko7, build from an isolated checkout of the reviewed revision.

```sh
nix build --no-link --print-out-paths .#nixosConfigurations.neko5.config.system.build.toplevel
nix build --no-link --print-out-paths -L .#neko5-state-test
```

The first output is the normal desktop system. The second uses KVM
and a smaller NixOS guest with the same [mount and identity module](../../modules/hosts/neko5/storage/ephemeral-root.nix).
The test creates a Btrfs image with disposable keys, boots twice, removes
the machine ID and checks both emergency mode and read-only rescue.
The guest has no network interface. Its test passwords belong only to that
image. Neither build changes the installed system.

The initrd checks the top level before mounting `/sysroot`. It requires
the prepared store, home, empty read-only template and boot identities.
Each service can require files beneath its preserved directory with
`lib.mkAfter` and `require_file`. Only after these checks does the initrd
replace `@root`. Never keep snapshots or durable subvolumes inside it.

Before any cutover,
prepare the declared state offline with writers stopped. Copy ownership,
ACLs and xattrs. Check the original machine ID and host fingerprints
against the restored backup. Provision `@persist/etc/login.yaml` with
the SOPS key `tenzyu-password` containing the encrypted login hash.
Test decryption with the host age identity. The host uses immutable
accounts. An unreadable or wrong hash can lock out local users even if
the initrd sees a nonempty file.

The separate [rescue system](../../modules/hosts/neko5/storage/rescue.nix)
uses the stock kernel and mounts the Btrfs top level read-only with log replay disabled.
Provision a separate root-only `rescue/password.hash` (0600, parent 0700)
on that volume. Keep the recovery credential offline. Select
`NixOS (neko5-rescue)` in the boot menu to inspect `/root/volume` without
starting desktop or network services. The rescue system has its own
initrd but still depends on the ESP and `@nix/store`.
Keep independent recovery media for failures of either.

The [disk configuration](../../modules/hosts/neko5/storage/disk.nix) limits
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

## Storage and boot

The [disk declaration](../../modules/hosts/neko5/storage/disk.nix) keeps the
ESP and swap in place. These sibling subvolumes share the data partition.

| Subvolume | Use |
| --- | --- |
| `@root` | Writable snapshot for `/`, including home and SSD-backed `/tmp`. Boot resets it. A live switch leaves it intact. |
| `@root-blank` | Empty read-only snapshot made before installation. Never mounted during normal operation. |
| `@nix` | Store, database and profiles mounted at `/nix` in the initrd. |
| `@persist` | Early mount at `/persist`. Contains machine state, login material and selected home data. |

Keep `boot.tmp.cleanOnBoot` enabled and `boot.tmp.useTmpfs` disabled.
New writes use Zstd level 1. A reflink shares existing extents without
recompressing them. The rescue entry mounts the top level read-only.

### Fresh installation on a blank replacement

Check the device, sector size and capacity first. Use disko only on a
verified blank disk. The creation hook snapshots the empty root.
Provision the credentials above, the declared state and the user's checkout
before running `nixos-install --root /mnt --flake .#neko5`. Confirm the
mounts under `/mnt` and keep recovery media until login works.

### Recover files on the installed SSD

Do not run disko on the installed disk. Boot `neko5-rescue` and inspect
the Btrfs top level at `/root/volume`. The retained `home/tenzyu`, `nix`,
`persist` and `scratch` belong to the previous layout. Leave them intact.
The current rescue entry still needs `rescue/password.hash`.

Copy missing files from `/root/volume/home/tenzyu` to separate storage.
Compare both versions offline with writers stopped. Check hidden paths,
symlinks and nested mounts against the target system's `etc/preservation.json`.
Confirm personal paths with the owner. Restore only selected data to
`@persist/home/tenzyu`, preserving numeric ownership, modes, ACLs and xattrs.
Omit generated Home Manager links. The initrd requires a nonempty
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
- The [stock kernel specialisation](../../modules/hosts/neko5/kernel/performance.nix)
  shares the normal root layout. Use it for kernel issues. Use read-only
  rescue for storage and identity failures.

Use `just boot` and reboot for mount or persistence changes. A generation
rollback selects code. It cannot restore mutable data.

## Inspect and reclaim state

Use `preserveAt.<feature>.users.<user>.directories` for home-relative paths.
The private NixOS module `_home-state` collects these contributions only on
hosts that import it. Review the evaluated inventory before moving data.
Parent directories created by Preservation do not keep their other children.

Use a feature name as the [Preservation](https://nix-community.github.io/preservation/configuration-options.html)
`preserveAt` key with `persistentStoragePath = "/persist"`. Use the normal boot stage for service data that can start empty.
Preseed directories selected for early boot. Check mode, parent permissions, first access and atomic replacement by the writer.
For key recovery follow [secrets and recovery](../cookbook/secrets-and-tailscale.md).

Disabling a feature stops mounting its data. Neither boot nor `just store-clean all` deletes it.

Run `just persist` on neko5. A retained owner includes the generation number.
Keep rollback generations until their data is no longer needed. Older
Preservation generations without an inventory block cleanup. Once their
profiles are gone, the former owner may be unknown. Review the contents
and backups before confirming `just persist-clean /persist/PATH` for one
exact `unclaimed` entry. The deletion is permanent.

## Verify after an update

After reboot, compare the selected and default entries in `bootctl list`
with the system profile and `/run/booted-system`. Check `systemctl --failed`,
`just persist`, Wi-Fi, Tailscale, SSH, remote builds and local login.
Verify that a disposable file in each of `/` and `/tmp` survives a switch
and disappears after reboot. Check that the machine ID, SSH fingerprints
and declared home data survive both operations. An undeclared home file must disappear. Verify `findmnt -T /nix/store` and the other Btrfs mounts show Zstd.
