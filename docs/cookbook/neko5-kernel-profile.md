# neko5 kernel profile

Retain the current bootable generation and `neko5-recovery` until the candidate passes the same workloads. Exclude both from garbage collection during testing.

## Observe and review

Run `just kernel scan` on neko5 before and after demanding workloads. Repeat
after resume, USB reconnects, networking changes and occasional VM use.
Reports stay in the home directory. Pass previous reports explicitly to
`just kernel plan BEFORE.json MORE.json`. Pass reports in chronological order. A missing historical name blocks
merge and verification. The user timer `neko5-module-history.timer` runs
modprobed-db storesilent after one minute and every 15 minutes. The first
run may only create the configuration. Check the next run with
`journalctl --user -u neko5-module-history.service`. Sampling can miss
short-lived modules. Explicit reserves cover those cases.

The scanner reads `$XDG_DATA_HOME/modprobed-db/modprobed.db` and the old
`$XDG_CONFIG_HOME/modprobed.db`, using the usual XDG defaults. Keep the
default DBPATH. An empty or malformed file fails the scan. With no file,
only live observations contribute. Stop the timer with
`systemctl --user stop neko5-module-history.timer` to pause collection.

The scan joins sysfs bindings and modalias candidates with the booted
modules.dep, modules.softdep and modules.builtin. Alias-only matches require
review. A disconnected device cannot prove that a driver is dispensable.
Review unresolved names before adding history from a different kernel.
Use `just kernel merge BEFORE.json MORE.json` to extend neko5.modules and
review the Git diff. Only module names belong in the repository. Removing a
previous observation requires explicit review. Do not commit raw reports.

## Update the kernel

All hosts use nixos-unstable for applications and system modules. The neko5
daily and recovery kernels and the neko7 kernel use `nixpkgs-stable`.
Run `nix flake update nixpkgs` to update the main pin in isolation.
Use `nix flake update nixpkgs-stable` for a kernel update. A full
`just update` can advance both. Review the kernel and config derivations
before scheduling a build.

## Resolve before compiling

Run `just kernel config > /tmp/neko5-config.diff`. The reference is the
pinned Zen config with the host patches before localmodconfig, not the
previously booted config. Save a resolved config before editing the profile.
Use `just kernel config --reference /path/to/saved.config` to compare with
that generation. The printed requirements path contains the
union of observations, initrd requests and hotplug reserves. The system
build checks boot.kernelModules against the resulting loadable and built-in
modules. If a requested driver is missing, add it to the matching reserve
group and rebuild. Service changes alone do not regenerate Kconfig. NixOS
uses autofs as an alias for autofs4. The Intel controller uses xhci_pci.
The AMD Promontory exception applies only to the compact profile.

Kbuild streamline_config.pl prunes unrequested modules outside LMC_KEEP.
The [host policy](../../modules/00-hosts/neko5/_internal/kernel-profile.nix)
groups hotplug modules, required symbols, selectors, protected Kconfig prefixes
and AF_ALG probes. Keep measured names in neko5.modules. A selector is
both requested before olddefconfig and checked afterwards. Multiple
selectors can enable one module. On this board, preserve Comet Lake,
HDA, AVS and SoundWire even when the runtime sample used only HDA.

The firewall uses the common netfilter Kconfig and the IPv4 and IPv6
trees. Matching `net/netfilter/Kconfig` keeps the common rules while
allowing localmodconfig to prune the separate `ipset` and `ipvs` trees.
Check legacy ipset rules and IPVS consumers before using this profile
on a load balancer or Kubernetes node. Restore `net/netfilter` in
`networkAndVM.keep` to reserve both trees. An observed module or boot
requirement still participates in localmodconfig outside those prefixes.
The crypto tree stays protected for dynamic requests such as iwd CMAC.

Kbuild chooses some reverse dependencies by iterating Perl hashes.
Fix the interpreter's hash seed and key order only for streamline_config.
`just kernel cost` first checks a second derivation with different ambient
Perl settings against the baseline byte for byte.

Run `just kernel cost` to resolve a config per protected group with only
that group's prefix protection removed, then one with all protections
removed. Each line gives the omitted group, resolved module setting count
and config path. Compare each to baseline independently. Dependencies
can overlap. These are diagnostic configs. They can lack dynamic netfilter
rules or crypto algorithms even when all symbol checks pass. A failed
assertion stops the measurement. Review changes
to built-ins as well as module settings. The diff reports effective values,
not a proof that every removed driver is physically incompatible.
An unresolved mapping, missing capability or unexpected feature loss
needs investigation before the full build.

## Build and boot

Use one checkout on neko7 and run `just kernel build` once, or let the main
producer build and the trusted main job validate the initrd. The installed
tree must contain all required names as modules or built-ins. CI assembles
the initrd after signed import. Never bypass missing modules.
Use the same revision on neko5. Check `just switch`, reboot, repeat the
workloads and run `just kernel scan` then `just kernel verify BEFORE.json AFTER.json`.
Verification checks the selected kernel store path, USB/PCI bindings and
the previously loaded names, module history, iwd and the declared AF_ALG probes. Reproduce identical connections and workload
before investigating missing names. Test actual audio, video, input,
network, suspend and latency separately. If boot fails, select the prior
generation or neko5-recovery from the boot menu. Restore the last working
profile before switching again.

## Reuse across kernel generations

Build inside the normal Nix sandbox on neko7. The compact profile compiles
from $NIX_BUILD_TOP/source so the changing dev output path cannot enter
Kbuild's include paths. After installation the source goes back under dev
and Kbuild rewrites its Makefile and source link for external modules.
The recovery specialisation uses the pinned nixpkgs `linuxPackages_zen`
without local kernel patches, module filtering or compiler-cache outputs.
The host policy checks its derivation against nixpkgs. Before activation,
build the recovery initrd and keep a working boot entry.

~~~sh
just realise nixosConfigurations.neko5.config.specialisation.neko5-recovery.configuration.system.build.initialRamdisk
~~~

The daemon's Linux sandbox gives independent builds the same visible
`/build/source` and `/build/build` paths. Keep the SDK restoration step.
Changing the top directory can change DWARF and the preprocessor key.
The MCP local store does not inherit this daemon hook.

The main producer retains up to 2 GiB of decoded local entries under
`/var/lib/neko5-kernel/shared/raw`. The [binary transport](ci-validation.md#neko5-kernel)
allows up to 1 GiB per generation including framing. Budget separately for the
index, filesystem overhead, one staged import, store roots and build
scratch. New promotions refresh entry mtimes and evict oldest entries
first. A reader racing eviction may compile a miss. No build writes
through the shared file backend. The producer validates the entire
incoming layout before replacing individual files atomically.
Unchanged entries skip decoding. During export, matching SHA-256 hashes
of both raw and encoded bytes allow copying the existing encoding.

Use `journalctl -u neko5-kernel` to check integrity errors, decoded counts
and retained bytes. A missing index uses the private fallback. To disable
the shared path, remove the hook in the host configuration and redeploy
through the normal reviewed workflow. To restore the previous producer
and private import, revert the cache change on both hosts. Preserve the
GC roots. Neither procedure requires deleting the cache.

For each build, check the selected seed and the hit/miss breakdown with
`nix log .#nixosConfigurations.neko5.config.boot.kernelPackages.kernel`.
An imported entry count alone does not establish reuse. The packed seed
is capped at 1 GiB. Header changes may legitimately invalidate results.
For diagnosis, compare CCACHE_DEBUG input text for the same object in two
independent derivations. Keep debug output local and out of shared seeds.

Run `just kernel seed-report BEFORE AFTER` with ccache 4.14
on PATH and two verified kcache directories. The report uses
[`ccache --inspect`](https://ccache.dev/manual/4.14.html) to compare the
last result recorded for each manifest. Results present in both samples
are reuse candidates. A previous manifest pointing to an absent result
indicates an incomplete seed. A changed result under the same manifest
warrants comparing the preprocessor inputs. For example, disabling IP_VS
changes the layout of struct sk_buff even in translation units outside
networking. Never ignore autoconf.h to raise the hit rate.

Counts describe retained keys. The byte cap can omit both manifest and
result, and the shared backend can retain older generations. Use the
build log for call counts and keep missing evidence unclassified.

On neko7, `just kernel build` retains the last successful local seed under
`$XDG_CACHE_HOME/nixfiles/kernel/last-kcache` (default cache directory
`~/.cache`). This optional mount takes precedence over the producer seed
for manual baseline builds when permitted by the daemon.

Run `just kernel probe` on neko7 for three isolated partial builds. The
first supplies a seed, the second inherits it, and the third checks that
four cold objects match the second build byte for byte. Set PREVIOUS_CONFIG
to a realised config store path to use a different first configuration.
Inspect ccache statistics in the build logs separately to measure hits.
These outputs contain local diagnostic data. Never publish them.
