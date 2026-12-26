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
initrd but still depends on the ESP and the original Nix store.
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
ESP and swap in place. All four Btrfs subvolumes share the data partition.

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

### Existing SSD

Never run the formatting steps on the installed disk. Use separate boot
media, verified backups and a stopped system. Build the target and save its
`etc/preservation.json` outside the source home first. Compare this list to
the actual data, including hidden directories, custom library locations,
symlinks and nested mounts. Resolve unknown personal paths with the owner.
Do not copy generated Home Manager links as durable data.

1. Mount Btrfs subvolid 5 privately. Confirm the original `nix`, `home`,
   `persist`, `scratch` and `rescue` contents. Check free metadata and data
   space. Stop on any existing destination or unexpected mount.
2. Create sibling subvolumes with `btrfs subvolume create` for `@root`,
   `@nix` and `@persist`. While `@root` is empty, run
   `btrfs subvolume snapshot -r @root @root-blank`. Verify
   `btrfs property get -t s @root-blank ro` returns `ro=true`.
3. Copy the entire stopped store and its database together with
   `cp -a --reflink=auto nix/. @nix/`. Copy the system state with
   `cp -a --reflink=auto persist/. @persist/`. Keep the originals and
   the top-level rescue credential. Active journal files can reject reflinks,
   so allow ordinary copies and check the exit status. Do not mount the old home or scratch.
4. Stage the reviewed home paths in a private directory on `@persist`.
   From the old home, use `cp -a --parents --reflink=auto` with reviewed
   relative paths and the absolute staging directory. Preserve the user's
   numeric ownership and mode on the staging directory. Verify contents,
   ACLs, xattrs, SSH keys and the checkout. Publish the complete directory
   by renaming it to the absent `@persist/home/tenzyu` on the same subvolume.
   The initrd requires a nonempty `.nixfiles/flake.nix` in this tree.
   Keep the original `home/tenzyu` untouched for recovery.
5. Mount the new layout at `/mnt`, including the ESP at `/mnt/boot`.
   An empty root cannot run `nixos-enter`. From the installation environment,
   use `nixos-install --root /mnt --system "$system" --no-root-passwd`
   with the reviewed system output available in the installer store.
   This prepares the boot entry without switching the running system.
   For subsequent layout updates from a running installation use `just boot`.
   Never use `switch` for cutover.
   The previous generation expects the old paths. Do not boot it against
   the new layout or allow the two copies to diverge.

Use the rescue entry to copy missing files from
`/root/volume/home/tenzyu` to separate storage. Restore only after comparing
both copies offline. Boot rollback does not merge data.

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

Ordinary `just switch` keeps the running root. Stage changes to persistence
mounts or boot layout for the next boot and reject live application of
those changes before activation. A generation rollback selects code.
It cannot restore mutable data.

## Inspect and reclaim state

Use `preserveAt.<feature>.users.<user>.directories` for home-relative paths.
The private NixOS module `_home-state` collects these contributions only on
hosts that import it. Review the evaluated inventory before moving data.
Parent directories created by Preservation do not keep their other children.

Use a feature name as the [Preservation](https://nix-community.github.io/preservation/configuration-options.html)
`preserveAt` key with `persistentStoragePath = "/persist"`. Use the normal boot stage for service data that can start empty.
Preseed directories selected for early boot. Check mode, parent permissions, first access and atomic replacement by the writer.
For key recovery follow [secrets and recovery](../cookbook/secrets-and-tailscale.md).

After a layout change, use `just boot` and reboot. Disabling a feature
stops mounting its data. Neither boot nor `just store-clean all` deletes it.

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
