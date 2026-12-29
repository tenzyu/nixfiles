# Keep neko5 system and home state on Btrfs with Preservation

The [neko5 host](../../../modules/hosts/neko5/configuration.nix)
uses Preservation directly. The [inventory](../../../modules/features/system/_preservation.nix) collects the native claims described in [ADR 0005](0005-configuration-ownership.md). The stock-kernel recovery variant shares
the same mounts. Use the offline rescue entry for mount or
identity failures.

## Build and test

On neko7, build from an isolated checkout of the reviewed revision.

```sh
nix build --no-link --print-out-paths .#nixosConfigurations.neko5.config.system.build.toplevel
just check neko5-state-test
```

The KVM check uses the [real mount and identity module](../../../modules/hosts/neko5/storage/ephemeral-root.nix) in a disposable offline guest. It covers rejected live layout changes, repeated boots, missing machine ID, emergency mode and read-only rescue. Neither build changes the installed host.

The initrd checks the top level before mounting `/sysroot`. It requires
the prepared store, home, empty read-only template and boot identities.
Each service can require files beneath its preserved directory with
`lib.mkAfter` and `require_file`. Only after these checks does the initrd
replace `@root`. Never keep snapshots or durable subvolumes inside it.

## Storage and boot

The [disk layout](../../../modules/hosts/neko5/storage/disk.nix) preserves ESP and swap. Every boot replaces `@root` (including HOME and SSD-backed `/tmp`) from an empty read-only `@root-blank`. A live switch keeps it intact. Sibling `@nix` and `@persist` survive replacement. Mount the store in the initrd and machine identity, login and selected home state early.

Keep `boot.tmp.cleanOnBoot` enabled and `boot.tmp.useTmpfs` disabled. Zstd level 1 applies to new writes. Reflinks retain existing compression. Rescue mounts the top level read-only.

## Declare persistent state

Use `preserveAt.<feature>.users.<user>.directories` for home-relative paths.
The private NixOS module `_home-state` collects these contributions only on
hosts that import it. Review the evaluated inventory before moving data.
Parent directories created by Preservation do not keep their other children.

Use a feature name as the [Preservation](https://nix-community.github.io/preservation/configuration-options.html)
`preserveAt` key with `persistentStoragePath = "/persist"`. Use the normal boot stage for service data that can start empty.
Preseed directories selected for early boot. Check mode, parent permissions, first access and atomic replacement by the writer.
For key recovery follow [secrets and recovery](../../human/cookbook/secrets-and-tailscale.md).

See [installation, recovery and cleanup](../../human/cookbook/neko5-recovery.md).
