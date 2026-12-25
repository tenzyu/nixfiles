# Rebuild neko5's system root on ext4

**Frozen design for a VM trial.** The installed laptop keeps its current
[ext4 root](../../modules/00-hosts/neko5/hardware-configuration.nix) until
the trial passes and the operator approves migration. This decision covers
neko5 only. It authorizes no data movement, activation or reboot.

## What survives a boot

Keep the existing ext4 partition. Give each cold boot a fresh directory on
that partition as its root. Use [Preservation](https://nix-community.github.io/preservation/)
to expose selected system state from a private persistent directory. Keep
the entire home tree, Nix store and database, and EFI partition intact.
Home Manager continues to own its links under the
[existing HOME policy](0003-home-layout-reuse-first.md).

This keeps root writes on SSD without reserving a RAM filesystem or
reformatting the disk. Page cache and kernel metadata still use memory.
An empty base needs no OverlayFS merge semantics. The cost is a custom
initrd mount sequence and space for an earlier root. If the sequence
requires a fork of NixOS stage 1 or fails the checks below, stay on the
current ext4 configuration and revisit this decision.

## Boot and recovery

1. In the systemd initrd, check and mount the existing ext4 filesystem
   once outside `/sysroot`. Use root-owned private directories for boot
   roots and persistence. Reject unexpected devices, aliases, symlinks
   and reused boot IDs. Never expose the backing tree to ordinary users.
2. Create a fresh directory keyed by boot ID. Bind it at `/sysroot`.
   Bind the existing `nix` and `home` trees and the dedicated persistent
   directory at their final locations under it. Make the store available
   before NixOS prepares the root. Keep `/boot` on the existing ESP.
   Keep `/tmp` inside the disposable disk root and retain
   [boot cleanup](../cookbook/nix-store-clean.md) on the original system.
3. Prepare early identities before their first readers. Fail into recovery
   if a required mount or provisioned identity is missing. Never silently
   create a second store, empty home or replacement identity.
4. Record a successful boot atomically only after the local login service, required
   mounts, identity checks and Home Manager activation are ready. A network
   outage must not prevent offline login. Keep the previous successful
   root for inspection. After success, reclaim older and failed boot
   directories with a oneshot restricted to known, unmounted boot roots.
   Refuse nested mounts, symlinks and unknown entries. Bound failed attempts
   to two unconfirmed roots, then require recovery. Insufficient space for another root stops
   rotation before any deletion. Never delete a root in the initrd.
5. Provide an independently bootable rescue entry with the original ext4
   mount logic and local administrative access. Protect its closure and
   boot files from GC and boot menu limits. The existing
   [stock kernel specialisation](../../modules/00-hosts/neko5/performance.nix)
   alone shares the root layout. Test rescue with a broken candidate initrd
   and without network access. Keep one authoritative copy of mutable
   state. Rescue must not start writers against stale copies.

Ordinary `just switch` keeps the running root. Stage changes to persistence
mounts or boot layout for the next boot and reject live application of
those changes before activation. A generation rollback selects code.
It cannot restore mutable data. Never boot a retired scratch root as a
substitute for restoring a backup.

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
| Boot and accounts | Machine ID, stable UID/GID allocation, local authentication, random seed and required timer stamps |
| SSH and sops-nix | Effective host keys and provisioned age identity. Follow [secrets and recovery](../cookbook/secrets-and-tailscale.md). |
| Networking | iwd profiles and Tailscale node state |
| Nix cache client | [Cache enrollment](../../modules/50-features/nix/nix-cache.nix) and the credentials needed to reach neko7 |
| Diagnostics | Preserve the existing bounded journal across failed boots. Leave rebuildable caches and root's trash disposable. |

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
- Interrupt rotation before and after the success record. Exercise missing
  persistence, full disk, nested mounts, repeated failures and rescue.
  Prove that no cleanup touches the live root, shared trees or unknown data.
- Measure idle memory, boot time, peak disk usage and cleanup I/O over
  repeated boots. Require bounded root retention, no new resident process
  and no RAM-backed root. Review measured regressions before deployment.
- Before cutover, inventory undeclared writes, test an independent backup
  restore and verify the rescue entry on hardware with approval. Check
  Wi-Fi, Tailscale identity, SSH, remote builds and the graphical session
  on the laptop. Preserve the original layout until recovery is proven.
