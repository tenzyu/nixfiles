# neko5 kernel profile

Protect the working generation and `neko5-recovery` from GC through boot, workload, suspend, USB and recovery media tests. Recovery tracks stock `linuxPackages_zen` from pinned nixpkgs. Only daily uses local patches, PDS tuning, filtered drivers and compiler cache. Daily lacks split module BTF.

## Observe on neko5

| Command | Procedure |
| --- | --- |
| `just kernel scan` | Save private reports before and after workloads, resume, reconnects, network changes and VMs. |
| `just kernel plan BEFORE.json MORE.json` | Review chronologically. Resolve aliases, unknown names and missing history before merge or verification. |
| `just kernel merge BEFORE.json MORE.json` | Extend [observations](../../../modules/hosts/neko5/system/neko5.modules) after testing. Review removals. Commit only names. Never prune disconnected devices. |

`neko5-module-history.timer` runs `modprobed-db storesilent` after one minute then every 15. Check the second run with `journalctl --user -u neko5-module-history.service`. Pause with `systemctl --user stop neko5-module-history.timer`. Keep DBPATH and defaults `$XDG_DATA_HOME/modprobed-db/modprobed.db` and legacy `$XDG_CONFIG_HOME/modprobed.db`. Absent history gives live names only. Invalid or empty files fail. Reserve transient drivers explicitly.

Attach tablet, keypad, camera, mic, Ethernet and hub. Repeat inventory after resume, on Wi-Fi and with recovery media. Compare all snapshots against unpacked modules.

```sh
just kernel inventory > ~/neko5-docked.json
jq -r '.loaded[]' ~/neko5-*.json | LC_ALL=C sort -u
just kernel inventory --compare "$modules"/lib/modules/* ~/neko5-*.json
```

## Build and boot

[Resolve first](../../agent/playbooks/neko5-kernel.md). Run `just kernel build` in one neko7 checkout or use trusted main CI with signed import. Require installed or built-in drivers and build the recovery initrd.

```sh
just realise nixosConfigurations.neko5.config.specialisation.neko5-recovery.configuration.system.build.initialRamdisk
```

With approval run `just switch` at the same revision on neko5 and reboot. Repeat workloads and connections, `just kernel scan` and `just kernel verify BEFORE.json AFTER.json`. Check store path, USB/PCI bindings, names, history, iwd and AF_ALG. Test initrd, filesystems, display, audio, input, network, suspend and latency. On failure boot the previous generation or neko5-recovery. Restore the working profile before switching again.

## Reuse across kernel generations

On neko7 inspect `journalctl -u neko5-kernel` for integrity, counts and retained bytes. Missing index selects private fallback. Manual baselines prefer the last successful local seed in `$XDG_CACHE_HOME/nixfiles/kernel/last-kcache` when mountable. Disable sharing by removing the host hook and redeploying through review. Revert both hosts' cache changes to restore the prior producer and private import. Preserve roots and cache.
