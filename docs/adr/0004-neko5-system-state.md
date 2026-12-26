# Keep neko5 system state on Btrfs with Preservation

The [neko5 host](../../modules/00-hosts/neko5/persistent-root.nix)
uses Preservation directly. The stock-kernel recovery variant shares
the same mounts. Use the independent offline rescue entry for mount or
identity failures.

## Build and test

On neko7, build from an isolated checkout of the reviewed revision.

```sh
nix build --no-link --print-out-paths .#nixosConfigurations.neko5.config.system.build.toplevel
nix build --no-link --print-out-paths -L .#neko5-state-test
```

The first output is the normal desktop system. The second uses KVM
and a smaller NixOS guest with the same [mount and identity module](../../modules/00-hosts/neko5/_internal/persistent-root.nix).
It creates disposable keys, checks a synthetic ext4 image and converts it
to Btrfs inside the build sandbox.
The guest has no network interface. Its test passwords belong only to that
image. The 512 MiB root limit is provisional. Neither build changes the
installed system. Use `just switch` for ordinary updates after migration.
Never live-switch between disk layouts. Stage the first boot separately
and keep the previous generation as the default until the new mounts,
credentials and network access have been verified. After migration the
old ext4 root contains stale copies. Inspect it from rescue and reconcile
state before attempting any rollback to that layout.

The host binds the backing volume's `nix`, `home`, `scratch` and
`persist` directories from beneath `/root/volume`. Before any cutover,
prepare the declared state offline with writers stopped. Copy ownership,
ACLs and xattrs. Check the original machine ID and host fingerprints
against the restored backup. Provision `persist/etc/login.yaml` with
the SOPS key `tenzyu-password` containing the encrypted login hash.
Test decryption with the host age identity. The host uses immutable
accounts. An unreadable or wrong hash can lock out local users even if
the initrd sees a nonempty file.

The separate [rescue system](../../modules/00-hosts/neko5/_internal/rescue.nix)
uses the stock kernel and mounts the Btrfs top level read-only with log replay disabled.
Provision a separate root-only `rescue/password.hash` (0600, parent 0700)
on that volume. Keep the recovery credential offline. Select
the Btrfs rescue entry in the boot menu to inspect `/root/volume` without starting
desktop or network services. The rescue system still depends on the ESP
and the original Nix store. Verify an independent recovery medium and
pin a known-good boot entry before retiring any generation.
The separately installed `neko5-btrfs-rescue.conf` uses files under
`/boot/EFI/neko5-btrfs` and the Nix GC root
`/nix/var/nix/gcroots/neko5-btrfs-rescue`. Check both when updating rescue.
Reserve the old `neko5-rescue.conf` and generations through 313 for ext4.
While preserving the conversion rollback option, keep `ext2_saved/image`
on the Btrfs top level and avoid running a balance.
The generated specialisation follows the current generation independently.

For an encrypted system-state archive, use a trusted recovery environment
and a private empty directory on a separate volume. Verify the archive
digest against the recorded copy, then run the following in that directory.

```sh
set -o pipefail
gpg --decrypt "$archive" | zstd -dc | tar --numeric-owner --acls --xattrs -xpf -
```

Inspect restored files before selectively restoring offline. The archive
uses paths relative to the old root. It excludes home and the Nix store.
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

The [Vimjoyer layout](https://vimjoyer.com/vid89-impermanent/disko/)
combines tmpfs root with Btrfs. Keep existing paths on the converted
volume. New writes use Zstd level 1. Reserve [Disko](https://github.com/nix-community/disko)
for blank replacement disks.

Before an [in-place conversion](https://btrfs.readthedocs.io/en/latest/btrfs-convert.html),
verify separate encrypted backups of the data, home, store, ESP and
partition table. Check the unmounted ext4 filesystem and preserve its
UUID. Never run conversion from a normal boot or activation. Keep the
old ext4 rescue entry alongside the Btrfs rescue entry during cutover.
An ext4-only generation cannot boot directly from Btrfs. Do not balance
the volume or remove `ext2_saved` while rollback is needed. Rolling back
loses later writes. Back them up separately first.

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
- Provide an independent rescue entry with the Btrfs mount logic
  and local administrative access. Protect its closure and boot files from
  GC and boot menu limits. The existing
  [stock kernel specialisation](../../modules/00-hosts/neko5/performance.nix)
  shares the root layout. Test rescue with a broken candidate initrd and
  without a network. Keep one authoritative copy of mutable state. Prevent
  rescue from starting writers against stale copies.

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

## Evidence required before migration

Use a disposable VM with the same converted Btrfs layout, systemd initrd and
synthetic credentials. Compare against the current layout under the same
workload. Record the revision, commands, results and missing checks per
[validation](../cookbook/ci-validation.md).

- Run two cold boots, ordinary switch, boot-only update and rollback.
  Check that a sentinel in the disposable root survives switch and disappears
  on reboot. Check persistent sentinels, ownership, private modes, local
  login, machine and SSH identities, Home Manager links and store access.
- Disable and re-enable one feature. Verify its state becomes unclaimed,
  survives GC, and reappears intact. Exercise a file replaced by rename.
- Exercise missing or malformed machine ID, unavailable age key, missing
  backing mounts, full disk, tmpfs exhaustion, interrupted boot and rescue.
  Test a large scratch write under `/tmp`. Verify Btrfs backing, survival
  across switch, removal on reboot and survival of adjacent persistent data.
- Compare idle and peak memory, swap, boot time and disk I/O with the
  ext4 baseline under the same workload. Measure tmpfs usage separately
  from reclaimable disk cache. Set the cap from peak usage with headroom.
  Require no new resident process. If memory pressure, latency or recovery
  is unacceptable, stop the rollout and reassess the layout.
- Before cutover, inventory undeclared writes, test an independent backup
  restore and verify the rescue entry on hardware with approval. Check
  Wi-Fi, Tailscale identity, SSH, remote builds and the graphical session
  on the laptop. Preserve the original layout until recovery is proven.
