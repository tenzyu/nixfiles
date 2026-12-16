# neko5 kernel profile

Keep the current bootable generation until the candidate passes the same
workloads. Keep the original neko5-recovery specialisation available.
Do not garbage-collect either fallback during testing.

## Observe and review

Run `just kernel-scan` on neko5 before and after demanding workloads. Repeat
after resume, USB reconnects, networking changes and occasional VM use.
Reports stay in the home directory. Pass previous reports explicitly to
`just kernel-plan BEFORE.json MORE.json`. The scanner also reads an existing
modprobed-db file under XDG_CONFIG_HOME. It does not start a recorder.

The scan joins sysfs bindings and modalias candidates with the booted
modules.dep, modules.softdep and modules.builtin. Alias-only matches require
review. A disconnected device cannot prove that a driver is dispensable.
Review unresolved names before adding history from a different kernel.
Use `just kernel-merge BEFORE.json MORE.json` to extend neko5.modules and
review the Git diff. Only module names belong in the repository. Removing a
previous observation requires explicit review. Do not commit raw reports.

## Resolve before compiling

Run `just kernel-config > /tmp/neko5-config.diff`. The reference is the
pinned Zen config with the host patches before localmodconfig, not the
previously booted config. The printed requirements path contains the
union of observations, NixOS boot requests and hotplug reserves. NixOS
uses autofs as an alias for autofs4. The Intel controller uses xhci_pci.
The AMD Promontory exception applies only to the compact profile.

Kbuild streamline_config.pl prunes unrequested modules outside LMC_KEEP.
Keep netfilter for dynamic rules and Intel audio for firmware-selected
topologies. olddefconfig resolves dependencies and selectors. Review changes
to built-ins as well as module settings. The diff reports effective values,
not a proof that every removed driver is physically incompatible.
An unresolved mapping, missing capability or unexpected feature loss
needs investigation before the full build.

## Build and boot

Use one checkout on neko7 and run `just kernel` once, or let the main
producer build and the publication job validate the initrd. The installed
tree must contain all required names as modules or built-ins. CI assembles
the initrd before publishing runtime outputs. Never bypass missing modules.
Use the same revision on neko5. Check `just switch`, reboot, repeat the
workloads and run `just kernel-scan` then `just kernel-verify BEFORE.json AFTER.json`.
Verification checks the selected kernel store path, USB/PCI bindings and
the previously loaded names. Reproduce identical connections and workload
before investigating missing names. Test actual audio, video, input,
network, suspend and latency separately. If boot fails, select the prior
generation or neko5-recovery from the boot menu. Restore the last working
profile before switching again.

## Reuse across kernel generations

Build inside the normal Nix sandbox on neko7. The compact profile compiles
from $NIX_BUILD_TOP/source so the changing dev output path cannot enter
Kbuild's include paths. After installation the source goes back under dev
and Kbuild rewrites its Makefile and source link for external modules.
The recovery profile keeps the original nixpkgs layout.

The daemon's Linux sandbox gives independent builds the same visible
`/build/source` and `/build/build` paths. Keep the SDK restoration step.
Changing the top directory can change DWARF and the preprocessor key.
The MCP local store does not inherit this daemon hook.

The main producer retains up to 2 GiB of decoded public entries under
`/var/lib/neko5-kernel/shared/raw`. That allows more than two full
1 GiB wire seeds after Base64 expansion. Budget separately for the
index, filesystem overhead, one staged import, store roots and build
scratch. New promotions refresh entry mtimes and evict oldest entries
first. A reader racing eviction may compile a miss. No build writes
through the shared file backend. The publisher validates the entire
incoming layout before replacing individual files atomically.
Unchanged entries skip decoding. During export, matching SHA-256 hashes
of both raw and encoded bytes allow copying the existing encoding.

Use `journalctl -u neko5-kernel` to check signature errors, decoded counts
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
independent derivations. Keep debug output local and out of public seeds.

On neko7, `just kernel` retains the last successful local seed under
`$XDG_CACHE_HOME/nixfiles/kernel/last-kcache` (default cache directory
`~/.cache`). This optional mount takes precedence over the producer seed
for manual baseline builds when permitted by the daemon.

Run `just kernel-probe` on neko7 for three isolated partial builds. The
first supplies a seed, the second inherits it, and the third checks that
four cold objects match the second build byte for byte. Set PREVIOUS_CONFIG
to a realised config store path to use a different first configuration.
Inspect ccache statistics in the build logs separately to measure hits.
These outputs contain local diagnostic data. Never publish them.
