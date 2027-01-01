# Operate the neko5 desktop

Jay and experimental Gamescope restore only declared home data at boot. See [checks](../../agent/playbooks/neko5-desktop.md) and [kernel recovery](neko5-kernel-profile.md).

## Stage and recover

1. Run `just plan` and `just build` on neko5. Check app paths and tests. Keep a working generation, credentials and Ctrl+Alt+F2 or SSH access. Get activation and reboot approval. Never switch mid-session. Change networking only on local VT.
2. Stage daily with `just boot`. For research run `system=$(just realise neko5-gamescope)` and inspect `"$system"` before installing.

   ```sh
   sudo nix-env -p /nix/var/nix/profiles/system --set "$system"
   sudo /nix/var/nix/profiles/system/bin/switch-to-configuration boot
   ```

3. Reboot to VT. Run `start-jay` or `start-gamescope` (native osu!, DISPLAY unset, internal Xwayland 0). After game exit restage daily and reboot.
4. Save work before `loginctl terminate-session SESSION_ID`. Never terminate SSH.

The ESP usually lists one generation. Roll back with `just boot` on a reviewed storage-compatible revision and reboot. Mutable data persists. Use `neko5-recovery` for kernel failures and [read-only rescue](neko5-recovery.md) for storage or identity failures.

## Jay controls

See `just desktop bindings`. `Super+;` arms one shortcut. Escape cancels. Number keys resync workspace cycling. Save work before removing outputs. Test PAM lock, unlock and recovery locally with approval before enabling `local.jay.idleLockMinutes` (off by default).

Super+Shift+Space → Application CPU weight or `app-cpu-weight` sets runtime weights 25/100/400. Check scope first. `app2unit -t scope -s app.slice -C -- firefox` cannot move existing instances. Restore 100.

```sh
systemctl --user list-units --type=scope --state=active 'app-*.scope'
read -r -p "Application scope from the list: " UNIT
systemctl --user show "$UNIT" -p Slice -p ControlGroup -p CPUWeight
systemctl --user set-property --runtime "$UNIT" CPUWeight=25
systemctl --user set-property --runtime "$UNIT" CPUWeight=100
```

Print copies Jay PNG. Super+Shift+S freezes via still/slurp/grim. Preserve selection on cancel or failure. History may contain secrets. Check focus and nested OSC 52 forwarding before changing privileges.

Restart Fcitx5 with Logo+Ctrl+I. In `fcitx5-configtool` put Karukan after keyboard for Logo+I or move Mozc UT back. Keep personal dictionaries. Agent harness completions live in T3. Check `fcitx5-diagnose`, `fcitx5-remote` and active `fcitx5-remote -n`. Test `GTK_IM_MODULE=fcitx` per new app only.

Super+N opens iwmenu. Use `wifi` or `iwctl` on VT. Keep passwords out of logs, argv and store. Keep iwd bus access restricted. Roll back and reboot on regressions.

## Applications and HuC

Run `chatterino`, add Twitch and use `/settitle <title>` or `/setgame osu!`. Rofi launches `skwir`, `zex`, `tty7-app`, `quiet_md`, `aviary` and `sysman`. For Sysman run `systemctl --user start sysmand.service` first and `systemctl --user stop sysmand.service` afterwards. Never enable the service or duplicate collection. Close apps before disabling. Keep data and keys.

Maintain `~/.local/opt/discord-phoenix/bin/discord-phoenix`. Run `discord-phoenix-native` after approved boot. Expect i915 value 2 and authenticated running HuC.

    sudo cat /sys/module/i915/parameters/enable_guc
    sudo find /sys/kernel/debug/dri -name huc_info -exec cat {} \;
    sudo journalctl -k -b --no-pager | grep -Ei 'i915.*(guc|huc|firmware)'

Test Low Power VBR.

    ffmpeg -hide_banner -loglevel warning -stats -vaapi_device /dev/dri/renderD128 \
      -f lavfi -i testsrc2=size=1280x720:rate=30 -vf format=nv12,hwupload \
      -c:v h264_vaapi -profile:v high -low_power 1 -rc_mode VBR \
      -b:v 2500k -maxrate 3000k -bufsize 3000k -bf 0 -frames:v 90 -f null -

With a viewer require H264, encoderIsHardware=true and rising framesEncoded and packetsSent. Compare osu! and OBS. Roll back and reboot on firmware failure or regression. Never force GuC submission, OBS Low Power or CCS changes.

## Audio and presentation

Close osu!, voice and video before switching. Restart PipeWire-Pulse then clients. Expect RR/20 data loops, H0 sink, Q64 driver and 441 follower. Test Discord alone, game restart, capture, pacing and 40-minute ERR deltas. Roll back and restart affected processes on regression.

Relaunch via `osu-lazer`. Match fullscreen map, native mode, OpenGL, embedded OTD and Limit8x. Verify environment, eDP-1 variant2, XRGB8888 Y_TILED without CCS, Direct Scanout and ~480 successful async flips/s (DRM 0x203). Check for sync fallback.

On EINVAL loops, lost scanout or regression, restore `tearingMode = null` and `disableIntelCcs = false` together and relaunch.

For immediate rollback run `jay randr output eDP-1 tearing set-mode variant3` and restart via prior launcher without `noccs`. Leave synchronization and kernel parameters unchanged.

## Daily boot

Check PDS sleep credit, dynamic full preemption, ACPI CPUFreq performance, platform turbo limits, all-CPU RCU offload without lazy batching and Kyber with default NVMe latencies where available.

```sh
cat /proc/cmdline
cat /sys/module/rcutree/parameters/enable_rcu_lazy
grep -H . /sys/block/nvme*n*/queue/scheduler
zgrep -E '^CONFIG_(ZEN_INTERACTIVE|SCHED_ALT|SCHED_PDS|SCHED_PDS_SLEEP_CREDIT|PREEMPT_DYNAMIC)=y' /proc/config.gz
nix shell nixpkgs#python3 -c python3 -c 'import os; print(round(os.sched_rr_get_interval(0) * 1e9))'
grep -H . /sys/devices/system/cpu/cpufreq/policy*/scaling_{driver,governor}
systemctl is-active neko5-cpu-latency.service
sudo od -An -td4 -N4 /dev/cpu_dma_latency
```

Stop `neko5-cpu-latency.service` to release 5 µs. Test with `just kernel latency 20` (5/20/100/2000 µs). Other clients may tighten it. Ctrl-C restores service. After forced kill run `sudo systemctl start neko5-cpu-latency.service`. Append `sched_pds_sleep_credit=0` for one boot. Boot normally to restore.

## USB recovery

Keep autosuspend, USB2 L1, USB3 U1/U2, port power-off and xHCI runtime suspend off where supported. Preserve sleep, wake and thermal protection. After reboot run `sudo neko5-usb-policy check` and `sudo journalctl -kf -n 0`. Recheck U1/U2 and port permissions after hub attachment. For drift run `sudo neko5-usb-policy apply`. Check hardware, links and firmware if disconnects persist. Avoid automatic resets. Reboot after rollback to restore sysfs.

### UCSI

Run `neko5-ucsi-recover --check`. **Disconnect all USB-C data, power and display cables** before `sudo neko5-ucsi-recover --usb-c-disconnected`. Require current-boot `error -EBUSY: PPM init failed` and bound ucsi_acpi. Leave present connectors bound. Stop on unknown states or other errors. Retry once only on a fresh failure cursor. Sysfs writes may outlast observation timeouts. Check PD and video separately.

Boot recovery is off. Set `local.features.ucsi-recovery.bootRecovery = true;` only with cables disconnected, charging and video unused and data interruption acceptable. Switching may start it. Test after reboot. Remove before USB-C charging or video. On failure inspect driver binding or roll back and reboot.
