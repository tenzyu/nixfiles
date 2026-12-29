# neko5 kernel profile

Protect the working generation and `neko5-recovery` from GC until the candidate
passes the same workloads, boot, suspend, USB and recovery media tests.
Recovery follows nixpkgs updates without pinning a binary.
See [kernel maintenance](../../agent/playbooks/neko5-kernel.md) for updates, diffs and experiments.

Daily driver coverage is narrower. Split module BTF is absent, limiting some type tracing
despite vmlinux BTF and DWARF.

## Observe and review

On neko5 run `just kernel scan` before and after demanding workloads, resume,
USB reconnects, network changes and occasional VM use. Save private reports in home.
Run `just kernel plan BEFORE.json MORE.json` in chronological order.
Missing historical names block merge and verification.

`neko5-module-history.timer` runs `modprobed-db storesilent` after one minute,
then every 15 minutes. The first run may only configure it. Check the next with
`journalctl --user -u neko5-module-history.service`.
Pause with `systemctl --user stop neko5-module-history.timer`.
Reserve short-lived modules explicitly. Sampling can miss them.

Keep DBPATH and XDG defaults for `$XDG_DATA_HOME/modprobed-db/modprobed.db`
and legacy `$XDG_CONFIG_HOME/modprobed.db`. Empty or malformed files fail scans.
Absent files leave only live evidence. Review alias-only matches and resolve unknown
names before importing another kernel's history. Never drop drivers based on disconnected devices.

After testing peripherals, extend the sorted [manifest](../../../modules/hosts/neko5/kernel/neko5.modules)
with `just kernel merge BEFORE.json MORE.json`. Review the Git diff, especially removals.
Commit only module names.

### Check attached devices

On neko5 attach tablet, keypad, camera, microphone, Ethernet and hub.
Run `just kernel inventory > ~/neko5-docked.json`. Repeat after resume, on Wi-Fi
and with recovery media. Keep snapshots outside Git. Review names only with
`jq -r '.loaded[]' ~/neko5-*.json | LC_ALL=C sort -u`.
Compare their union against unpacked modules.

```bash
just kernel inventory --compare "$modules"/lib/modules/* ~/neko5-*.json
```

Comparison fails on missing modules and covers only observed names. Before further cuts test initrd drivers,
root and boot filesystems, display, audio, input, networking and suspend on hardware.

## Build and boot

Optionally run `just kernel build` in one neko7 checkout or use the main producer
and trusted main job. CI assembles and validates initrd after signed import.
Require every name installed or built in.

Select `neko5-recovery` for broader stock `linuxPackages_zen` checked against pinned nixpkgs.
Only daily uses local patches, PDS settings, inventory filtering and compiler-cache outputs.
Keep a working boot entry. Build recovery initrd before activation.

~~~sh
just realise nixosConfigurations.neko5.config.specialisation.neko5-recovery.configuration.system.build.initialRamdisk
~~~

With approval run `just switch` on neko5 at the same revision and reboot.
Repeat workloads and connections before diagnosing missing names.
Run `just kernel scan`, then `just kernel verify BEFORE.json AFTER.json` for selected
kernel store path, USB/PCI bindings, previous names, history, iwd and declared AF_ALG probes.
Test audio, video, input, network, suspend and latency separately.

If boot fails, select the previous generation or neko5-recovery in the boot menu.
Restore the last working profile before switching again.

## Reuse across kernel generations

On neko7 check `journalctl -u neko5-kernel` for integrity errors, decoded counts
and retained bytes. Missing index means private fallback. To disable sharing,
remove the host hook and redeploy through review. To restore the prior producer
and private import, revert both hosts' cache changes. Preserve GC roots and cache.

Check seed, hits and misses in `nix log .#nixosConfigurations.neko5.config.boot.kernelPackages.kernel`.
Imports cannot prove reuse. Headers can invalidate results. Compare same-object
CCACHE_DEBUG inputs across independent derivations. Keep debug output local and outside seeds.

With ccache 4.14 on PATH run `just kernel seed-report BEFORE AFTER` on two verified kcache
directories. Compare last results per manifest via [`ccache --inspect`](https://ccache.dev/manual/4.14.html).

- Shared results suggest possible reuse. A retained previous manifest missing its result means an incomplete seed.
- For changed results under one manifest compare preprocessor inputs.
  Disabling IP_VS changes struct sk_buff even outside networking. Never ignore autoconf.h for hits.

Only retained keys count. The 1 GiB packed limit can exclude both keys.
Shared storage may retain older generations. Get call counts from logs. Leave missing evidence unclassified.

On neko7 `just kernel build` saves the last successful local seed in
`$XDG_CACHE_HOME/nixfiles/kernel/last-kcache` (default cache `~/.cache`).
When the daemon permits this mount, manual baseline builds prefer it over the producer seed.
