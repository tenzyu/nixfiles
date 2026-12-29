# Operate and verify the neko5 desktop and Gamescope

Jay (daily) and Gamescope (on-demand native DRM research) reset home at boot and restore declared data.
Hyprland remains selectable but disabled.

The ESP normally lists one generation. To roll back, stage a reviewed storage-compatible revision
with `just boot` and reboot. Use `neko5-recovery` for kernel failures and
[read-only rescue](neko5-recovery.md) for storage or identity failures.
See [desktop checks and measurements](../../agent/playbooks/neko5-desktop.md) before changing the session.
For build failures, see [store maintenance](nix-store-clean.md) and [whole-DAG realisation](nix-remote-realisation.md).

## Build, enter and recover

Build on neko5 without activation.

```sh
just plan
just build
```

Verify the build, required checks and unchanged application paths. Obtain operator approval.
Stage the normal profile with `just boot`. For research, run `system=$(just realise neko5-gamescope)`
and inspect `"$system"`. The operator can then run
`sudo nix-env -p /nix/var/nix/profiles/system --set "$system"` and
`sudo /nix/var/nix/profiles/system/bin/switch-to-configuration boot`.
Never switch mid-session.

Reboot and log in on a local text VT. Run `start-jay` (normal) or `start-gamescope` (research).
`start-gamescope` launches osu! directly via native xdg-shell with DISPLAY unset and exits with the game.
The pin still accesses internal Xwayland server 0. Expect no nesting, shared launcher,
desktop workspaces or guaranteed screen sharing. Restage the normal profile and reboot afterwards.

Keep a known-good generation and another VT (**Ctrl+Alt+F2**) or SSH session.
Save work before running `loginctl terminate-session SESSION_ID`. Never terminate SSH.
Roll back if needed. Mutable data persists.

With approval, test manual PAM lock, unlock and recovery locally before relying on the locker
or setting `local.jay.idleLockMinutes` (off by default).

## Daily interaction

Inspect the rendered base and mode bindings.

~~~sh
just jay-bindings
~~~

Pinned Jay TOML lacks relative workspace actions. The cycle tracks numbered keys only.
Press one after mouse or bar selection to resynchronise.
Rofi supports run and drun. Use a terminal for shell operators.
Custom and desktop menus accept listed actions only.

## Jay-native controls

See [Jay configuration](../../../modules/features/desktop/jay/default.nix) and [native control design](../../agent/memory/jay-book-native-design.md).

Press **Super+;** for one shortcut. Mako shows help for six seconds without taking focus.
The bar stays blue until a bound key (including inherited shortcuts) restores its color
before acting. Unbound keys keep the mode active. Re-entry refreshes both cues.
If the bar is hidden, consult help or exit with Escape. Reload restores base bindings and theme.

Jay starts without virtual output or scratch overlay. Save or move windows before output removal.
Test physical output restoration and capture routing before streaming.

## Application scopes and on-demand CPU weight

On Jay only, unprivileged shortcuts, Rofi commands and custom terminal actions use transient
user scopes in `app.slice` with `PartOf=graphical-session.target`.

Open **Super+Shift+Space → Application CPU weight** or run `app-cpu-weight`.
Select an active scope (relaunch if needed). Choose Background (25), Normal (100)
or Priority (400). Restore Normal for interactive work. Weights are relative and runtime-only.
They set no percentage, reservation, real-time priority, GPU policy or quota.

```sh
systemctl --user list-units --type=scope --state=active 'app-*.scope'
read -r -p "Application scope from the list: " UNIT
systemctl --user show "$UNIT" -p Slice -p ControlGroup -p CPUWeight
systemctl --user set-property --runtime "$UNIT" CPUWeight=25
systemctl --user set-property --runtime "$UNIT" CPUWeight=100
```

Inspect the cgroup first, especially for D-Bus or terminal launches.
`app2unit -t scope -s app.slice -C -- firefox` creates a scope but cannot move an existing
single-instance process. No global changes, freezer or background monitor apply.

## Clipboard, cursor and Japanese input

Only trusted capture/restore, screenshots and Fcitx5 get Jay's privileged socket
(all capabilities without root). Rofi stays unprivileged.
cclip and cclipd use ext-data-control-v1. cclipd targets 512 regular entries with 160-byte previews
(private 0700 directory, singleton flock), one MIME representation and no grouped HTML/file semantics.
Password-manager hints are honored, but unmarked secrets can enter history. Upstream queues and payloads lack hard limits.

The picker checks numeric IDs against its snapshot and releases the lock FD before restore.
Previews time out after two seconds. Area capture freezes hover menus with `still` before `slurp`.
`Print` skips freezing. Cancel or capture failure preserves clipboard contents.

Herdr 0.9.5 lacks OSC 52 selection (upstream #6035). On Jay a private PATH shim
rejects only stock Herdr's exact native wl-copy call to trigger OSC 52 fallback.
Pane callers are unaffected. SSH already prefers OSC 52. Alacritty allows writes only.
Keep stock substitution and derivation. Remove the shim when upstream adds selection.

Keep hardware cursors enabled (Adwaita 24 via store-backed Xcursor before launch).
Jay's privileged hook starts Fcitx5 after D-Bus import and clipboard startup.
After switching, restart Fcitx5 with Logo+Ctrl+I. In `fcitx5-configtool`,
add Karukan immediately after the keyboard for Logo+I. Check `fcitx5-remote -n`
while active. Kana and dictionary conversion work during the first background
model and tokenizer download from Hugging Face. Move Mozc UT back to restore it.

Keep dictionaries. Check fcitx5-configtool, fcitx5-diagnose, fcitx5-remote and fcitx5-remote -n.
QT_IM_MODULE=fcitx applies only to Jay. Prefer native GTK text-input-v3.
Test GTK_IM_MODULE=fcitx fallback on a new app.

If copying fails, check focus, policy and selection before changing privileges.
Keep existing agents running. Each nested multiplexer must forward OSC 52.
See the [clipboard test](../../agent/playbooks/neko5-desktop.md#check-clipboard-delivery).

## Twitch chat and stream information

The [Chatterino feature](../../../modules/features/desktop/chatterino.nix) uses stock `chatterino2`. Launch `chatterino` from the application launcher.
Add Twitch in account settings. Use `/settitle <title>` and `/setgame osu!` in your channel.
You manage credentials and preferences. No native messaging or autostart applies.

## Discord Phoenix (optional standalone client)

Install and update `~/.local/opt/discord-phoenix/bin/discord-phoenix` manually.
Use `discord-phoenix-native` or **Discord Phoenix (native)**.
The [launcher](../../../modules/features/desktop/discord-phoenix.nix) scopes nix-ld, GStreamer and
static CJK fonts to Phoenix without downloading or patching Discord.
System fonts, packaged Discord and manual launchers stay unchanged.

[GNOME Keyring](../../../modules/features/desktop/gnome-keyring.nix) provides Secret Service via login PAM.
After approved activation and fresh login, verify login persistence across relaunch.
Compare Japanese glyphs, voice and GPU rendering with manual launch.
Global shortcuts portal support remains unverified.

`phoenix-runtime` checks SONAMEs and H.264/AAC MP4 decoding with a stand-in.
Restart via `discord-phoenix-native` and play an embedded MP4 with audio.
VA-API defaults to active graphics. For Go Live check Intel H.264 probe, PipeWire frames
and viewer video. Neither probe nor stream indicator proves encoding.

Phoenix requests H.264 High / EncSliceLP / VBR. With HuC disabled, the operator saw
CQP-only Low Power rate control and `vaCreateConfig` returning `VA_STATUS_ERROR_INVALID_VALUE`.
After an approved boot into the new generation, check HuC.

    sudo cat /sys/module/i915/parameters/enable_guc
    sudo find /sys/kernel/debug/dri -name huc_info -exec cat {} \;
    sudo journalctl -k -b --no-pager | grep -Ei 'i915.*(guc|huc|firmware)'

Expect parameter 2, authenticated/running HuC and no GuC submission.
Retest 720p30 H.264 High Low Power VBR with installed iHD or available FFmpeg.

    ffmpeg -hide_banner -loglevel warning -stats -vaapi_device /dev/dri/renderD128 \
      -f lavfi -i testsrc2=size=1280x720:rate=30 -vf format=nv12,hwupload \
      -c:v h264_vaapi -profile:v high -low_power 1 -rc_mode VBR \
      -b:v 2500k -maxrate 3000k -bufsize 3000k -bf 0 -frames:v 90 -f null -

Then start Phoenix with a viewer and verify H264, encoderIsHardware=true,
and increasing framesEncoded and packetsSent. Compare osu! presentation
and OBS behaviour against the previous generation. If firmware loading
fails or presentation regresses, roll back and reboot. Do not force GuC submission or modify CCS.

## Native applications

Use Rofi or run `skwir`, `zex`, `tty7-app`, `quiet_md`, `aviary` or `sysman`.
Disable in-app updates where possible. Update immutable packages through Nix generations.
Zex opens directories. Skwir owns neither directories nor portals.
xdg-open keeps XDG menus and shared MIME resolution.

Run `systemctl --user start sysmand.service` before Sysman and
`systemctl --user stop sysmand.service` afterwards. Never enable the upstream service
or run another collector. Recording starts manually without root or extra Jay privileges.
Expect five-second samples, 15 seconds for processes and cgroups and 30 for hwmon.
Check the journal for permission errors. Crash logs skip forced fsync.
tty7 starts its session server on demand. Compare identical agent workloads in Herdr and tty7 separately.

Before disabling a feature, stop sysmand and close affected apps. Preserve data, databases and keyring entries.

## Demand-driven desktop

See the [capability-path audit](../../agent/memory/neko5-capability-paths.md) before removing services.
Daily and Gamescope share networking and file services. Never switch networking over SSH.

Use Super+N for iwmenu via Rofi or the wifi alias for iwctl.
Configure iwd credentials with iwctl on a local VT. Keep passwords out of logs, argv and the Nix store.
Ensure iwd D-Bus policy allows the existing admin. Never broaden system bus access to all users.
iwd handles Wi-Fi and IP. Restrict dhcpcd to Ethernet en* or eth*.
Keep resolvconf, configured nameservers, Tailscale, SSH firewall admission, IME and audio.

- Check scanning, selection, hidden and saved networks, password masking, cancellation and resume reconnect.
- Verify Ethernet preference, IPv4/IPv6, DNS, MagicDNS, bidirectional tailnet SSH and cache/remote builds.
  Validate captive portals, enterprise EAP and unusual interface names explicitly.
- Without GVFS activation, check file opening, osu beatmap/skin associations, removable media,
  GTK FileChooser recents, trash and remote URIs. Roll back and reboot on any required capability regression.

[tenzyudotcom](https://github.com/tenzyu/tenzyudotcom) owns transcript receiver lifecycle. Preserve the archive and pairing token.

## Audio acceptance

Keep direct RTKit and scoped osu! audio. Close osu!, VC and video clients before approved switching.
Restart PipeWire-Pulse, then clients. During play expect RR/20 data loops, sink H0, driver Q64 and follower 441.
Test Discord alone, osu! exit and restart, capture graph, 40-minute ERR deltas, continuity and pacing.
On regression roll back and restart affected processes. The portal remains available.

## Presentation acceptance and rollback

After separately approved activation relaunch via `osu-lazer`. Git and CI grant no approval.
Match fullscreen map, native mode, OpenGL and Limit8x. Check effective eDP-1 variant2,
process environment, XRGB8888 Y_TILED without CCS, Direct Scanout and ~480 steady successful
async flips/s (DRM flags 0x203). Settings and Draw count cannot prove this.
Unsupported async flips can fall back to sync.

Check desktop, other fullscreen clients, Discord/IME, audio and thermals.
Reject material regressions, osu! EINVAL loops or lost Direct Scanout.
Restore `tearingMode = null` and `disableIntelCcs = false` together and relaunch.
For immediate rollback run `jay randr output eDP-1 tearing set-mode variant3`
and restart osu! without `noccs` via prior launcher. Keep synchronization and kernel parameters unchanged.

## Source ownership and performance policy

See [configured values](../../agent/playbooks/neko5-desktop.md#source-ownership-and-performance-policy).
Daily Zen uses PDS sleep credit (default on) and dynamic full preemption.
On Zen 7.3.8, ZEN_INTERACTIVE selects the Liquorix PDS base slice of 2,097,152 ns.
After updates expect 2097152 even for normal tasks because the alternative scheduler
returns its base slice. Check ACPI CPUFreq performance, platform turbo limits,
RCU offload on all CPUs without lazy batching and Kyber where available with default NVMe latencies.

The system-wide 5 µs request can raise idle power even on battery.
Stop `neko5-cpu-latency.service` to release it until next start.
After daily boot, check the kernel, every policy and global latency in microseconds.
Other clients can tighten the bound.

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

## USB reliability-first power policy

Across all hubs and devices, policy disables autosuspend, USB2 hardware L1, USB3 U1/U2,
port power-off and xHCI PCI runtime suspend where supported. Ports lack bus/class uevents.
Enforcement runs on hub interface bind and once at boot or switch without polling.

A 2109:0812 VL812 SuperSpeed disconnect storm took down downstream 0b95:1790 AX88179 Ethernet.
The USB2 companion stayed connected in that excerpt. LPM remains unconfirmed.
Post-enumeration enforcement leaves an initial race and cannot prevent hardware faults.
Sleep, wakeup, kernel recovery and safety protections remain enabled.

After activation and reboot, check the policy and record a kernel log baseline.

```sh
sudo neko5-usb-policy check
sudo journalctl -kf -n 0
```

Recheck after attaching a hub with USB2 and USB3 devices. Verify each available U1/U2 status
alongside port permissions. On drift, run `sudo neko5-usb-policy apply` for present objects.
Compare hub and child disconnect counts over comparable multi-hour workloads excluding unplug and sleep.
If disconnects persist under verified policy, diagnose hardware, links and firmware. Avoid automatic USB resets.
Reboot after rollback to restore sysfs. Expect higher idle power and possible thermal effects.
Preserve CPU/GPU policy and thermal protection.

## UCSI recovery (no custom kernel)

On BIOS 3.70 / EC 2.0, Linux 7.3.8 sometimes reports
`error -EBUSY: PPM init failed` without registering Type-C ports.
A traced late rebind succeeded without AML override, blacklist or kernel patch.
A firmware race remains unproven.

```sh
neko5-ucsi-recover --check
```

Disconnect USB-C data, power and display cables before recovery.

```sh
sudo neko5-ucsi-recover --usb-c-disconnected
```

Recovery requires the matching current-boot journal error and bound ucsi_acpi.
It leaves present connectors bound and stops on unknown states or other errors.
A second and final rebind requires a fresh failure cursor. Check USB PD and video separately.

Startup recovery is **disabled by default**. Only opt in if USB-C charging and video are unused
and temporary data interruption is acceptable. Disconnect USB-C cables before enabling
`local.features.neko5-hardware.ucsiBootRecovery = true;` because live switching may start it.
Test after reboot. No periodic worker remains. Only observations time out.
Kernel sysfs writes can take longer.

Remove the opt-in before USB-C charging or video. On failure inspect driver binding
or roll back and reboot. Avoid unlimited retries. This cannot fix the USB-A SuperSpeed hub.

## Kernel experiments

See the [kernel profile](neko5-kernel-profile.md) for driver coverage, boot checks and recovery.
Use the [kernel playbook](../../agent/playbooks/neko5-kernel.md) for config changes and build experiments.

On an active neko5, `just kernel latency 20` temporarily substitutes a PM QoS
request for the daily service. Supported values are 5, 20, 100 and 2000 µs.
Other clients can lower the effective value. Ctrl-C restores the service.
After a forced kill, run `sudo systemctl start neko5-cpu-latency.service`.
For a one-boot PDS comparison append `sched_pds_sleep_credit=0` in the boot
loader. The next ordinary boot restores the compiled default. This Zen
version selects the PDS base slice at compile time.
