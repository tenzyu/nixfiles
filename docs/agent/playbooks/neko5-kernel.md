# Maintain and benchmark the neko5 kernel

Start with [hardware observations and recovery](../../human/cookbook/neko5-kernel-profile.md).
Keep the bootable generation and recovery entry. Obtain approval for activation and reboot.

## Update the kernel

Update apps and modules across hosts with `nix flake update nixpkgs` (nixos-unstable).
For both neko5 kernels and neko7 update `nixpkgs-stable` with `nix flake update nixpkgs-stable`.
`just update` can advance both. Review kernel and config derivations before building.

## Resolve before compiling

The [host module](../../../modules/hosts/neko5/kernel/performance.nix) protects hotplug, recovery
and development support. Daily localmodconfig uses neko5.modules regardless of builder.
Names cannot enable drivers absent from the starting config.

Run `just kernel config > /tmp/neko5-config.diff` against host-patched pinned Zen before localmodconfig.
Save the resolved config before editing for `just kernel config --reference /path/to/saved.config`.

Check printed requirements (observations, initrd requests and reserves).
The build checks required symbols before compilation and observed names and boot.kernelModules
against installed modules and built-ins before activation. Add missing drivers to
[reserve groups](../../../modules/hosts/neko5/kernel/profile.nix) and rebuild.
Service edits alone leave Kconfig unchanged. NixOS aliases autofs to autofs4.
Intel uses xhci_pci. The AMD Promontory exception applies only to compact.

Keep observations in neko5.modules and AF_ALG probes in host policy. streamline_config.pl prunes unrequested modules
outside LMC_KEEP. Request selectors before olddefconfig and check afterwards.
Several can enable one module. Preserve Comet Lake, HDA, AVS and SoundWire despite HDA-only samples.

With common `net/netfilter/Kconfig` and IPv4/IPv6 protected, `ipset` and `ipvs`
remain prunable. Check legacy ipset and IPVS consumers before load balancer or Kubernetes use.
Restore `net/netfilter` in `networkAndVM.keep` for both. Observations and boot requirements
still count elsewhere. Protect crypto for dynamic requests like iwd CMAC.

Run `just kernel cost`. Perl hash iteration affects reverse dependencies.
Pin seed and key order only for streamline_config. Require byte-identical baseline
results under different ambient Perl settings before comparing costs.

Compare each prefix omission and the final all-omitted config independently against
baseline because dependencies overlap. Check group, resolved module count, path and
built-ins. Failed assertions stop measurement. Passing cannot guarantee dynamic netfilter
or crypto support. Effective values cannot prove hardware incompatibility.
Resolve unknown mappings, missing capabilities and unexpected losses before building.

## Check build and cache isolation

On neko5, `just switch` requests Zen image and modules together on neko7 first
(the registered plan's only single kernel root request). Store hits skip compilation.
Cold Kbuild uses the [shared thread count](../../../operations/kernel/cache.nix) when CPUs suffice
except in two-core CI. Daemon limits govern prerequisites and unrelated builds.

Use neko7's Nix daemon sandbox. Stable `/build/source` and `/build/build` paths protect
DWARF and preprocessor keys from changing dev paths. Keep SDK restoration from
$NIX_BUILD_TOP/source to dev, including Makefile and source link rewrites for external modules.
The MCP local store lacks this daemon hook.

Target ccache pairs private storage with a [read-only file backend](https://ccache.dev/manual/latest.html#_remote_storage_backends).
Extra boot.kernelPatches use a privately decoded compact baseline seed.
Nix may build missing baselines. Baselines can read verified producer entries across configurations.
Export only fresh local hits and misses, prioritising keys absent from the shared index,
then recent hits. Standalone seeds can omit older hits.
Compare export `new_keys` with subsequent remote hits and cacheable misses.

Allow up to 2 GiB decoded in [main producer](../../human/cookbook/ci-cache.md)
`/var/lib/neko5-kernel/shared/raw` and 1 GiB framed per [transport](../../human/cookbook/ci-cache.md#neko5-kernel)
generation. Budget separately for index, filesystem overhead, one staged import, roots and scratch.
Promotions refresh mtimes and evict oldest first. Racing readers may compile misses.
Builds never write through the backend. The producer validates the entire layout before
atomic per-file replacement and skips unchanged decodes. Export reuses encodings
when raw and encoded SHA-256 hashes match.

## Kernel experiments

On neko7 run `just kernel probe`. Three isolated partial builds produce a seed,
inherit it, then compare four cold objects byte for byte with the second build.
Set PREVIOUS_CONFIG to a realised config store path to vary the first config.
Measure hits separately via ccache logs. Never publish local diagnostics.

- On neko7 run `just kernel lab sched` for the scheduler or `just kernel lab full`
  for an experimental image and modules.
- On idle hardware run `just kernel lab bench` for five objects across three empty local
  caches. Each handoff requires hits and hash comparison. Private trees and logs disappear on exit.

sched and full request the selected seed with compilation disabled and cache under `$XDG_CACHE_HOME/nixfiles/kernel`.
The lab uses pinned source without Nix packaging patches. Flags and paths affect reuse.
It never installs or publishes outputs.

## Full warm build on neko7

Idle the producer and reserve full build space. Run `just kernel warm`.
The [driver](../../../operations/kernel/warm.sh) fetches or builds reference image, modules and seed,
replays once, then repeats with ccache logging only on cacheable misses. No activation occurs.

The [replay](../../../operations/kernel/warm.nix) pins the reference derivation, uses only its decoded
seed as backend and forces Kbuild with a unique ID. [Nix rebuild](https://nix.dev/manual/nix/stable/command-ref/new-cli/nix3-build.html)
compares even the history-dependent seed. Reject differences in config, bzImage, System.map
or any installed in-tree module.

Record load and repeat before comparing revisions. Report preBuild to postBuild and
postBuild including seed export separately in seconds. Exclude setup, configuration,
installation and verification. For setup through postBuild divide direct plus preprocessed
hits by cacheable calls. Remote hits overlap.

The optional [ccache trace](https://ccache.dev/manual/4.14.html) counts separately.
Require an explanation for every cacheable miss. Report only the summary.
Never publish experimental outputs. See [seed diagnostics](../../human/cookbook/neko5-kernel-profile.md#reuse-across-kernel-generations).
Two absent keys cannot prove eviction. For present results that missed, check backend and entry integrity.

## One-symbol incremental Kbuild on neko7

On idle neko7 reserve two full object trees and private caches.
Run `just kernel warm incremental` and save the printed report path.
The [experiment](../../../operations/kernel/incremental.py) shares warm replay's locked kernel,
read-only snapshot, make flags and goals. It never installs, activates or publishes kernels.

Time fresh_a on an empty tree, then noop_a on the unchanged tree. Run incremental_b on A's tree with PANIC_TIMEOUT
changed from 0 to 1. Compare against fresh_b with B's config at the same absolute path.
Both B runs start with empty local caches and identical source and compiler snapshots.
Only the output tree differs.

Report make `seconds` plus B's `config_seconds` for olddefconfig and kernel.release.
Exclude hashing. Repeat and report ranges. Fixed order, page cache and concurrent work can bias timings.

[fixdep](https://github.com/torvalds/linux/blob/master/scripts/basic/fixdep.c)
tracks prerequisite CONFIG tokens, even comments like CONFIG_PANIC_TIMEOUT in
7.3.8 include/linux/panic.h. Expect possible broad invalidation. Kbuild checks saved commands
and newer inputs. Preserve .cmd files, generated headers and mtimes together.

kernel/panic.c reads the symbol. IKCONFIG embeds kernel/config_data.gz.
Require one changed config line and changed panic.o, configs.o and image.
Compare SHA-256 manifests for A/no-op and B/B across those outputs, System.map,
Module.symvers, modules.order and every selected raw .ko. Require matches to detect
[stale outputs](https://www.cst.cam.ac.uk/~acr31/pubs/licker-buildrules.pdf).
Results cover only this edit. Look for include/config/PANIC_TIMEOUT among newer prerequisites.
Use `just kernel warm` for installed files.

[Upstream timings](https://lkml.iu.edu/hypermail/linux/kernel/2611.0/11922.html)
separate full, incremental and no-op builds on different hardware and configs.
Do not extrapolate speedups. Linux 7.3.8 runs Rust in prepare before object traversal
even with direct C hits. The [parallel Rust proposal](https://lkml.iu.edu/hypermail/linux/kernel/2611.3/01051.html)
moves dependencies to consumers and handles generated exports, external modules and docs.
Do not delete the prerequisite in isolation.

- For recursive make `spans`, subtract start from end in seconds. Never sum overlaps.
  Markers preserve commands. Check rust before objects, then vmlinux_a (archive),
  vmlinux_o (relocatable link), modpost, vmlinux and modfinal.
- Compare `mean_cores` (child user plus system CPU seconds divided by wall seconds)
  with job count. Only fresh_a samples Make's process group by name every ~100 ms.
  R (including runnable) and D (uninterruptible sleep) estimate concurrency.
  Samples miss short jobs and cannot measure CPU share or disk wait.
- `events` timestamps selected link, kallsyms, BTF and compression messages in seconds.
  Overlap obscures completion and critical path.
- Compare Kbuild V=2 `actions`, `reasons` and `cc_targets` with noop_a before attributing
  rebuilds to incremental_b. Inspect up to 32 CC examples per pass and incremental_b's
  top 20 newer prerequisites (last three path parts at most). `ccache` covers one make
  invocation excluding configuration. Measure baseline latency with unprofiled `just kernel warm`.
