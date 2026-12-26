# Keep neko5 system state on ext4 with Preservation

The [neko5 host](../../modules/00-hosts/neko5/hardware-configuration.nix)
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
It creates disposable keys and an ext4 image inside the build sandbox.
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
uses the stock kernel and a read-only mount of the original ext4 volume.
Provision a separate root-only `rescue/password.hash` (0600, parent 0700)
on that volume. Keep the recovery credential offline. Select
`neko5-rescue` in the boot menu to inspect `/root/volume` without starting
desktop or network services. The rescue system still depends on the ESP
and the original Nix store. Verify an independent recovery medium and
pin a known-good boot entry before retiring any generation.
The separately installed `neko5-rescue.conf` uses files under
`/boot/EFI/neko5-rescue` and the Nix GC root
`/nix/var/nix/gcroots/neko5-rescue`. Check both when updating rescue.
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
existing ext4, swap and EFI partitions. Describe mounts with NixOS
`fileSystems`. Mount ext4 once at a private backing path. Bind its existing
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

The [Vimjoyer example](https://vimjoyer.com/vid89-impermanent/disko/)
uses Disko to provision a fresh disk with Btrfs subvolumes. This migration
reuses a populated disk. Revisit [Disko](https://github.com/nix-community/disko)
for reproducible installation on a blank replacement drive once a restore
test needs partition creation and formatting. Keep provisioning outside
normal activation.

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
- Provide an independent rescue entry with the original ext4 mount logic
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

## Keep declarations local

Pin Preservation as a NixOS input. Enable it on neko5 only. Use its
[native options](https://nix-community.github.io/preservation/configuration-options.html)
under `preservation.preserveAt."/persist"`. Shared feature modules must
still evaluate when the feature or host policy is disabled. Each feature
declares its own state with its existing enable condition. Keep common
boot identities in one host integration. Use the evaluated declarations
for inspection and tests. No second manifest, per-package registry,
background scanner or parallel user persistence layer.

| Owner | State to verify before migration |
| --- | --- |
| Boot and accounts | Preserve `/var/lib/nixos` in the initrd for stable account allocation. Preserve `/var/lib/systemd/timers` and handle the random seed before its first reader. Keep existing timer policies. |
| SSH and sops-nix | Effective host keys and `/var/lib/sops-nix/key.txt` before consumers start. Follow [secrets and recovery](../cookbook/secrets-and-tailscale.md). |
| Networking | Keep `/var/lib/iwd` (0700) and `/var/lib/tailscale` available before their services start. |
| Bluetooth | Preserve `/var/lib/bluetooth` (0700) only when Bluetooth is enabled. Retain existing pairing data offline while disabled. |
| Nix cache client | [Cache enrollment](../../modules/50-features/nix/nix-cache.nix) and the credentials needed to reach neko7 |
| Diagnostics | Preserve `/var/log` before journal flush and retain the journal limits. Leave rebuildable caches and root's trash disposable. |

This table identifies consumers for review. Derive paths from effective
service settings where possible. Check owner, mode, parent permissions,
first access and atomic replacement by the writer. Use directory binds for
mutable sets, and explicitly choose early setup or links where required.
Avoid persisting all of `/etc`, `/var` or `/root`. Keep private material
out of Git and the store.

Disabling a feature removes its mounts on the next boot. Report unclaimed
persistent data for review, including overlapping declarations and older
generations that may still need it. Neither boot cleanup nor
`just store-clean all` may delete it. Reclamation requires explicit approval.
A user application needs no persistence entry while home remains durable.

## Evidence required before migration

Use a disposable VM with the same single ext4 layout, systemd initrd and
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
  Test a large scratch write under `/tmp`. Verify ext4 backing, survival
  across switch, removal on reboot and survival of adjacent persistent data.
- Compare idle and peak memory, swap, boot time and disk I/O with the
  ext4 baseline under the same workload. Measure tmpfs usage separately
  from reclaimable disk cache. Set the cap from peak usage with headroom.
  Require no new resident process. If memory pressure, latency or recovery
  is unacceptable, keep the existing ext4 root and reopen the decision.
- Before cutover, inventory undeclared writes, test an independent backup
  restore and verify the rescue entry on hardware with approval. Check
  Wi-Fi, Tailscale identity, SSH, remote builds and the graphical session
  on the laptop. Preserve the original layout until recovery is proven.
