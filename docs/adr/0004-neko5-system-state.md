# Keep neko5 system state on Btrfs with Preservation

The [neko5 host](../../modules/hosts/neko5/configuration.nix)
uses Preservation directly. The [system inventory](../../modules/features/system/_preservation.nix) collects the native claims described in [ADR 0005](0005-configuration-ownership.md). The stock-kernel recovery variant shares
the same mounts. Use the offline rescue entry for mount or
identity failures.

## Build and test

On neko7, build from an isolated checkout of the reviewed revision.

```sh
nix build --no-link --print-out-paths .#nixosConfigurations.neko5.config.system.build.toplevel
nix build --no-link --print-out-paths -L .#neko5-state-test
```

The first output is the normal desktop system. The second uses KVM
and a smaller NixOS guest with the same [mount and identity module](../../modules/hosts/neko5/storage/persistent-root.nix).
The test creates a Btrfs image with disposable keys, boots twice, removes
the machine ID and checks both emergency mode and read-only rescue.
The guest has no network interface. Its test passwords belong only to that
image. Neither build changes the installed system.

The initrd runs `check-state` before the bind mounts. The host prepares the
backing directory with `mkBefore`. The shared inventory checks declared files,
directories and machine identity. Services use `mkAfter` to call `require_file`
for indispensable files inside preserved directories, such as the Tailscale
identity. Paths are absolute within the persisted tree. A missing, empty or
symlinked required file stops the boot.

The host binds the backing volume's `nix`, `home`, `scratch` and
`persist` directories from beneath `/root/volume`. Before any cutover,
prepare the declared state offline with writers stopped. Copy ownership,
ACLs and xattrs. Check the original machine ID and host fingerprints
against the restored backup. Provision `persist/etc/login.yaml` with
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

Use a bounded tmpfs root with the systemd initrd and
[Preservation](https://nix-community.github.io/preservation/). Keep the
existing data, swap and EFI partitions. Describe mounts with NixOS
`fileSystems`. Mount the Btrfs top level once at a private backing path. Bind its existing
`nix` and `home` directories to `/nix` and `/home`, a dedicated state
directory to `/persist` and a separate scratch directory to `/tmp`.
Keep the entire home tree under the [existing HOME policy](0003-home-layout-reuse-first.md).
Keep `/boot` on the ESP. Restrict access to the backing tree so alternate
paths cannot bypass store protection or expose old credentials.

Use native mount dependencies and `neededForBoot` for the backing volume,
`/nix`, `/persist` and paths needed before activation. Ensure systemd can
reach the store before preparing the root. Validate existing sources before
bind mounts or tmpfiles can create substitutes. Missing storage, home or
provisioned identities must stop boot and leave recovery available.
Avoid root rotation, custom deletion scripts and an extra resident service.

Give coding agents SSD scratch space. Use a root-owned mode 1777 directory
dedicated to `/tmp`, mounted before boot cleanup and before any writers.
Keep `boot.tmp.useTmpfs = false` and `boot.tmp.cleanOnBoot = true`. Check
the [cleanup rule](../cookbook/nix-store-clean.md) against the mounted
directory. A switch must leave running jobs' files intact. Exclude scratch
from backups and durable application state.

[Disko](../../modules/hosts/neko5/storage/disk.nix) declares the GPT slots,
partition boundaries and mount options for this SSD. Check the device,
sector size and capacity before provisioning a blank replacement disk.
The Btrfs directories share the same free space. New writes use Zstd level 1.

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
  Rotate through the encrypted source. Local password edits on tmpfs
  disappear at reboot. Verify offline login and sudo with synthetic secrets.
- The [stock kernel specialisation](../../modules/hosts/neko5/kernel/performance.nix)
  shares the normal root layout. Use it for kernel issues. Use read-only
  rescue for storage and identity failures.

Ordinary `just switch` keeps the running root. Stage changes to persistence
mounts or boot layout for the next boot and reject live application of
those changes before activation. A generation rollback selects code.
It cannot restore mutable data.

## Inspect and reclaim system state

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
and files under `/home` and `/persist` survive both operations.
