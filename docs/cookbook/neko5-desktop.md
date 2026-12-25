# Operate and verify the neko5 desktop and Gamescope

Jay is the daily desktop. Gamescope is a separate native DRM research
output, built only on request. Hyprland remains selectable in
source but disabled on neko5. Both configurations preserve HOME, kernel, Mesa/i915,
official osu! package, HID, audio, thermal, network and SSH policy.

The workstation selects desktop tools, OBS Studio, and EasyEffects independently.

## Update osu! lazer

Run `nix flake update osu-lazer` to update the official lazer AppImage
independently of the system's nixpkgs pins. Review the `flake.lock` diff.
The new version takes effect after the updated neko5 configuration is activated.

The [launcher](../../modules/50-features/gaming/osu-lazer.nix) uses only the
[repinek package](https://github.com/repinek/osu-lazer-flake). Jay, Gamescope
and SplitCast capture all call `osu-lazer`. Game settings stay writable.

## Source ownership and performance policy

The [host declaration](../../modules/00-hosts/neko5/configuration.nix), [hardware policy](../../modules/00-hosts/neko5/performance.nix), [Gamescope comparison](../../modules/00-hosts/neko5/specialisations.nix), and [audio integrations](../../modules/60-integrations/audio/) own the configured values. Inspect effective options with `nix run .#operator -- inspect` or `nix eval`; verify runtime values separately.

Preserve scoped osu! ALSA negotiation, RTKit, hardware thermal protection, native Direct Scanout and independent USB capture. Do not introduce global quantum overrides, manual RT promotion, forced GPU clocks, or another resource governor without evidence. Keep the declared reclaim policy; do not infer frame-time gains from sysctl or zram configuration. Preserve the native flip margin and i915 FBC/PSR/DC/DDB policies unless measurements justify a change.

The daily neko5 profile builds the pinned Zen kernel with PDS sleep credit and dynamic full preemption.
On Zen 7.3.8, ZEN_INTERACTIVE selects the Liquorix PDS base slice of
2,097,152 ns. Sleep credit is enabled by default. After a kernel update,
verify that the interval below still reads 2097152. The alternative scheduler
returns its base slice for this syscall even for a normal task.
The host selects ACPI CPUFreq performance and leaves turbo limits to the platform.
RCU callbacks are offloaded on all CPUs with lazy batching disabled.
NVMe disks select Kyber when available and retain the kernel latency defaults.

The 5 µs CPU latency request applies system-wide, including on battery. It can
increase idle power. Stop `neko5-cpu-latency.service` to release it until the
next start. Boot the previous generation to roll back the whole policy.

After booting the daily profile, verify the running kernel, every policy and the effective global
latency in microseconds. Other clients can request a tighter bound.

```sh
cat /proc/cmdline
cat /sys/module/rcutree/parameters/enable_rcu_lazy
grep -H . /sys/block/nvme*n*/queue/scheduler
zgrep -E '^CONFIG_(ZEN_INTERACTIVE|SCHED_ALT|SCHED_PDS|SCHED_PDS_SLEEP_CREDIT|PREEMPT_DYNAMIC)=y' /proc/config.gz
cat /proc/cmdline
nix shell nixpkgs#python3 -c python3 -c 'import os; print(round(os.sched_rr_get_interval(0) * 1e9))'
grep -H . /sys/devices/system/cpu/cpufreq/policy*/scaling_{driver,governor}
systemctl is-active neko5-cpu-latency.service
sudo od -An -td4 -N4 /dev/cpu_dma_latency
```

Keep the game's mutable fullscreen, OpenGL, embedded OTD and Limit8x settings for comparable osu! measurements. Nix does not overwrite these settings. HuC authentication is intended to enable the hardware encoding path, not to force GuC submission or OBS Low Power Encoding. Verify actual firmware and rate-control capabilities after reboot.

Firefox retains upstream capability detection and renderer trimming; do not force GPU features from package presence. The [visibility policy](https://github.com/mozilla-firefox/firefox/blob/FIREFOX_161_0_RELEASE/docshell/base/CanonicalBrowsingContext.cpp#L2077-L2103) and [renderer trimming](https://github.com/mozilla-firefox/firefox/blob/FIREFOX_161_0_RELEASE/gfx/webrender_bindings/RendererOGL.cpp#L382-L399) are revision-bound rationale, not measurements of memory savings. Store maintenance and remote-build recovery are described in [store maintenance](nix-store-clean.md) and [whole-DAG realisation](nix-remote-realisation.md).

## USB reliability-first power policy

neko5 opts out of USB runtime autosuspend, USB2 hardware L1, USB3 U1/U2,
USB port power-off, and xHCI PCI runtime suspend. The policy is host-local,
independent of device identifiers and physical port numbers. It applies to
root hubs, downstream hubs and their devices. No periodic poller is installed.
The hub interface's bind event is used because the port objects themselves
do not have a device bus/class uevent. An activation oneshot also reconciles
existing objects on boot and switch. Sysfs controls that do not exist on the
device are not applicable.

The policy addresses a 2109:0812 VL812 SuperSpeed-only disconnect storm
(which also removed its downstream 0b95:1790 AX88179 Ethernet interface).
The observed USB2 companion hub did not disconnect in the same log excerpt.
No claim is made that LPM is the confirmed cause or that hardware faults are
preventable. Userspace hotplug enforcement follows enumeration and does not
eliminate the initial enumeration race. System sleep, normal wakeup, kernel
error recovery and safety protections are not disabled.

After activating and rebooting, verify the live policy and record the kernel
log baseline:

```sh
sudo neko5-usb-policy check
sudo journalctl -kf -n 0
```

Verify again after attaching a hub with USB2 and USB3 devices; check each
available U1/U2 status, not just port permission. If the check reports drift,
`sudo neko5-usb-policy apply` reconciles currently present objects. Compare
unintended hub/child disconnect counts over comparable multi-hour workloads,
excluding manual unplug and sleep. Disconnects despite verified policy
require physical/link/firmware diagnosis rather than automatic USB resets.
Rollback by booting the previous NixOS generation (a switch alone does not
restore already-written sysfs values). Expect increased idle power and
potential thermal impact; keep CPU/GPU and thermal protection policy intact.

## D-Bus activation ownership

neko5 registers D-Bus services and policy through `services.dbus.packages`,
not through the general system profile. This follows the ownership change
proposed in nixpkgs#549241. The host-local compatibility layer deduplicates
provider store paths and explicitly registers systemd, GameMode and the
selected input-method package. It leaves the other hosts unchanged.

The system build validates the actual service files by (system/session bus,
D-Bus Name), not by filename. The legacy profile projection retains the
previous package selection and is used to verify that no activation or policy
is lost. Duplicate names, missing registrations, and changed service
definitions fail the build. New system applications with D-Bus activation
must declare the provider through `services.dbus.packages` at its owning
module; do not restore implicit profile discovery to silence a failure.

```sh
nix build --no-link .#checks.x86_64-linux.neko5-dbus-activation-contract
```

The full check uses actual package outputs and is also a required system
build check; the small fixture test runs in the standard validation suite.
The contract covers NixOS-managed service directories, not independently
installed user/XDG service files. Reboot after switching, then compare
`journalctl -b -t dbus-broker-launch` and verify portal, IME, Wi-Fi, RTKit,
GameMode and Secret Service behavior. Roll back via the previous generation
if a regression is observed.

## UCSI recovery (no custom kernel)

On BIOS 3.70 / EC 2.0, Linux 7.3.8 intermittently reports
`error -EBUSY: PPM init failed` and registers no Type-C port.
A traced late driver rebind succeeded on the unmodified kernel. This is a
recovery workaround, not proof of the underlying firmware race. No AML
override, blacklist, or kernel patch is installed.

```sh
neko5-ucsi-recover --check
```

Disconnect USB-C data, power and display cables before recovery.

```sh
sudo neko5-ucsi-recover --usb-c-disconnected
```

Recovery requires the matching current-boot journal error and the bound
ucsi_acpi driver; a present connector is never deliberately unbound.
At most two rebinds are performed, with a fresh failure cursor required
before another attempt. Unknown states and different errors stop recovery.
The connector check is not a test of USB PD or video functionality.

Automatic startup recovery is **disabled by default**. If USB-C is not
used for charging or video and a temporary USB-C data interruption is
acceptable, explicitly set
`local.features.neko5-hardware.ucsiBootRecovery = true;`.
Enable it with USB-C cables disconnected and test after reboot; enabling
the service in a live switch may start it. No periodic worker remains.
The timeout bounds observations, not time spent in kernel sysfs writes.
Remove the opt-in if USB-C charging or video will be used. If recovery
fails, reboot using the previous generation or inspect the driver binding;
do not increase retry counts indefinitely. The unrelated USB-A SuperSpeed
hub failure is outside this recovery's scope.

## Build, enter and recover

Build without activation on neko5:

```sh
just plan
just build
```

Verify the build, required checks and unchanged application paths. Obtain operator approval.
Use `just boot` to stage the normal profile.
For the research profile, explicitly build `nix build .#neko5-gamescope`.
After inspection, an operator can stage that result with
`sudo nix-env -p /nix/var/nix/profiles/system --set "$(readlink -f result)"`
and `sudo /nix/var/nix/profiles/system/bin/switch-to-configuration boot`.
Retain the previous normal generation and reboot into it after the experiment.
Do not switch during a session. After reboot, log in on a local text VT.
Run `start-jay` on normal neko5 or `start-gamescope` on the research generation.
`start-gamescope` launches osu! directly. No nested compositor or shared launcher. Gamescope exits with the
game, uses native xdg-shell, unsets DISPLAY for osu!, and still needs its
internal Xwayland server (pinned source accesses server 0). It has no
desktop workspaces or promised screen sharing.

To recover, open another VT with **Ctrl+Alt+F2** or connect over SSH.
Save your work before you run `loginctl terminate-session SESSION_ID`.
Never terminate the SSH session. Reboot to the previous known-good generation if necessary.
Rollback does not reverse mutable data. Manual locking is configured; automatic idle locking is not.
Do not rely on locking until local PAM, lock/unlock and recovery are verified.

## Daily interaction

The active mode's help is generated from its action entries in the Jay feature. Inspect the selected base and mode bindings directly from the rendered configuration:

~~~sh
nix eval --json '.#nixosConfigurations.neko5.config.home-manager.users.tenzyu.xdg.configFile."jay/config.toml".text' --apply 'text: let c = builtins.fromTOML (builtins.unsafeDiscardStringContext text); in { inherit (c) shortcuts modes actions; }'
~~~

The native workspace cycle tracks numbered keyboard selections only; the pinned TOML action set has no relative current-workspace action.
Changes made with the mouse or bar do not update its state.
Use a numbered workspace key to resynchronise. Rofi retains its native run
and drun modes; use an explicit shell or terminal for shell operators.
Custom and desktop action menus use fixed allowlists.

## Jay-native controls

[Jay configuration](../../modules/50-features/desktop/jay.nix) generates TOML from Nix action data. See [native control design](../memory/jay-book-native-design.md).

Build the normal system and its schema check without activation:

```sh
nix build --no-link .#nixosConfigurations.neko5.config.system.build.toplevel
nix build --no-link .#checks.x86_64-linux.jay-config-schema
```

After operator approval and a fresh local login into the new generation,
verify the existing workspace/launcher/IME/clipboard/audio/game contracts first.

Super+; latches the native one-shot desktop mode, turns the built-in bar blue, and shows a six-second Mako shortcut reference without taking focus. Every bound shortcut, including inherited shortcuts, consumes the latch and restores the configured bar color before performing its action. Escape exits; unbound keys do not consume the latch. Re-entering the mode refreshes the reference and blue bar. Reload restores the normal theme and base bindings. The notification is a reference, not a persistent mode-state indicator; the bar projects the mode transitions. If the bar is hidden, use the reference or Escape. The same action entries produce the reference and bindings. Named disjoint composition rejects overlapping core, workspace, integration and mode keys; application argv has one owner. No polling, extra bar, timer or helper daemon is used. The virtual output and scratch
overlay are not created at startup. Before removing the virtual output, move
or save any windows there. Validate physical output restoration and capture
routing before using it for streaming. Native full capture is a separate
path, not an implementation of frozen area selection. Compare resolution,
cursor, color, multiple-output behavior and failure/cancel clipboard semantics.

Do not rely on the locker until an approved local PAM/lock/unlock test has
succeeded. Prepare another local VT/SSH recovery path first. Automatic idle
locking remains off; `local.jay.idleLockMinutes` can opt in after manual acceptance. Keep the known-good boot generation.

```sh
just jay-audit
just desktop-audit 10
```

The first command uses only read-only Jay JSONL queries as the session user.
The full audit also includes Jay's version, PID, output, input, idle, Xwayland
and color-management state. The privileged Linux memory sampler drops to the
invoking user for Jay queries. No automatic trace, tree dump, keypress capture
or clipboard capture is performed. Review the output for local device and
unit identifiers before sharing. A missing display/query is reported, not
silently substituted. The existing I/O PSI exclusion remains in force.

## Runtime closure

Normal neko5 has no Xwayland server selection, Parsec XWayland launcher, xclip or Steam Gamescope session/helper. Steam and GameMode remain. The Gamescope comparison alone selects its compositor and Xwayland server. Reusable feature definitions remain available. X11 libraries can still occur as dependencies of native applications; do not mistake a library name for an Xwayland server.

```sh
just closure-audit > closure.json
nix run .#operator -- closure-why
```

Compare unique store paths and NAR sizes between realized generations; shared paths are counted once. NAR size is neither resident memory nor physical disk blocks freed by GC. The evaluated direct-package policy is checked in host-policy; actual transitive runtime references require the realized closure.

## Application scopes and on-demand CPU weight

The app2unit feature owns the derived, read-only `local.app2unit.scope` record: managed slice and argv prefix. Jay shortcuts, Rofi command templates, custom terminal launches and the CPU-weight selector consume that record. No consumer redeclares its scope arguments. Disabling the feature removes the prefix and CPU-weight helper, but keeps the normal application launch path.


Keep the local VT `start-jay` launcher: Jay 1.15.1 directly controls logind
and [upholds the graphical session target](https://github.com/mahkoh/jay/blob/v1.15.1/src/user_session.rs).
Do not add a second session manager. The [app2unit feature](../../modules/50-features/desktop/app2unit.nix)
uses the stock package. Jay's non-privileged application shortcuts, Rofi
command launches and custom terminal actions create transient user scopes
in `app.slice` with `PartOf=graphical-session.target`. Existing D-Bus
activation, portal, clipboard, IME and compositor startup are unchanged.
The Gamescope research generation does not use these Jay integrations.

Use **Super+Shift+Space → Application CPU weight** (or run
`app-cpu-weight`). Select an active application scope and choose
Background (25), Normal (100) or Priority (400). The operation is
user-scoped, runtime-only, and makes no automatic decisions. It is not a
CPU percentage, reservation, real-time priority, GPU scheduler control,
or fixed CPU quota. A scope that exits cannot be adjusted; re-launch it
if needed. Restore Normal (100) when the workload becomes interactive.

Equivalent CLI operations:

```sh
systemctl --user list-units --type=scope --state=active 'app-*.scope'
read -r -p "Application scope from the list: " UNIT
systemctl --user show "$UNIT" -p Slice -p ControlGroup -p CPUWeight
systemctl --user set-property --runtime "$UNIT" CPUWeight=25
systemctl --user set-property --runtime "$UNIT" CPUWeight=100
```

For an ad hoc new application, `app2unit -t scope -s app.slice -C -- firefox`
uses the same mechanism. A single-instance application already running
outside a scope is not migrated by a new invocation. D-Bus-activated or
terminal-launched applications can belong to other units; inspect the
actual cgroup before tuning. No global weight change, freezer, GPU patch,
permanent quotas or background monitor is introduced.

After an approved activation and a fresh local login, verify that
`systemctl --user is-active graphical-session.target` reports active.
Launch Firefox and osu! through their shortcuts, inspect their independent
scopes and verify the weight menu changes and restores only the selected
scope. Smoke-test Rofi run/drun (including Terminal=true entries), the
custom terminal actions, normal exit/relaunch, clipboard and IME. Confirm
that quitting Jay ends its graphical session and the scoped applications,
without affecting an unrelated SSH session. These are runtime acceptance
checks, not performance claims.

## Discord Phoenix (optional standalone client)

The [Phoenix feature](../../modules/50-features/desktop/discord-phoenix.nix)
launches the manually installed binary at
`~/.local/opt/discord-phoenix/bin/discord-phoenix` through
`discord-phoenix-native` or the **Discord Phoenix (native)** application
entry. It scopes nix-ld libraries and the static CJK font workaround to
that process. The system variable fonts, existing Discord package and
manual launchers remain unchanged. Obtain and update the standalone
binary manually; this feature does not download or patch Discord.

The independent [GNOME Keyring feature](../../modules/50-features/desktop/gnome-keyring.nix)
provides Secret Service with native login PAM integration. After an approved
activation and fresh login, verify that Phoenix retains login across a
normal exit and relaunch. Check Japanese glyphs, voice and GPU rendering
against the manual launch. Global shortcuts portal support is not implied.

The launcher supplies GStreamer core and app/video libraries to Phoenix and
its media helpers, with a matching scanner and explicit core/base/good/bad/libav
plugin search path. It does not install codecs into global nix-ld paths.
The `phoenix-runtime` flake check exercises SONAME loading and H.264/AAC MP4
decoding through the actual launcher using a stand-in process. After activation,
restart Phoenix via `discord-phoenix-native` and play an embedded MP4 with audio;
the check does not exercise the manually installed Phoenix binary or its UI.

The launcher exposes libva to Phoenix and its codec probe and defaults
VA-API driver discovery to the active system graphics closure. For Go Live,
verify that the Intel H.264 encoder probe succeeds, PipeWire captures
frames, and a viewer receives encoded video. Probe success or an active
stream indicator alone does not establish successful encoding.

Phoenix requests H.264 High / EncSliceLP / VBR. On neko5 the operator
observed disabled HuC, CQP-only Low Power rate control, and
`vaCreateConfig` returning `VA_STATUS_ERROR_INVALID_VALUE`.
After an approved boot into the new generation, check:

    sudo cat /sys/module/i915/parameters/enable_guc
    sudo find /sys/kernel/debug/dri -name huc_info -exec cat {} \;
    sudo journalctl -k -b --no-pager | grep -Ei 'i915.*(guc|huc|firmware)'

Expect parameter 2 and authenticated/running HuC. GuC submission is not
enabled. Repeat the 720p30 H.264 High Low Power VBR test with the installed
iHD driver (or use already available FFmpeg):

    ffmpeg -hide_banner -loglevel warning -stats -vaapi_device /dev/dri/renderD128 \
      -f lavfi -i testsrc2=size=1280x720:rate=30 -vf format=nv12,hwupload \
      -c:v h264_vaapi -profile:v high -low_power 1 -rc_mode VBR \
      -b:v 2500k -maxrate 3000k -bufsize 3000k -bf 0 -frames:v 90 -f null -

Then start Phoenix with a viewer and verify H264, encoderIsHardware=true,
and increasing framesEncoded and packetsSent. Compare osu! presentation
and OBS behaviour against the previous generation. If firmware loading
fails or presentation regresses, boot the previous generation from
systemd-boot; do not force GuC submission or modify CCS.

## Twitch chat and stream information

The [Chatterino feature](../../modules/50-features/desktop/chatterino.nix)
installs the stock `chatterino2` package from the locked nixpkgs. Start
`chatterino` from the application launcher and add the Twitch account in
its account settings. In your own channel, `/settitle <title>` and
`/setgame osu!` update stream information without opening the Creator
Dashboard. Authentication and application preferences remain user-managed;
no native-messaging registration or autostart is configured by nixfiles.

## Clipboard, cursor and Japanese input

Only trusted capture/restore, screenshots and Fcitx5 use the privileged
Wayland socket (all Jay protocol capabilities, not root). Rofi runs on the
ordinary socket. cclipd uses a private 0700 directory and singleton flock;
regular clipboard only, 512-entry retention target, 160-byte previews.
Both cclip and cclipd use ext-data-control-v1.
One MIME representation is retained; grouped HTML/file semantics are not
preserved. Upstream password-manager hints are honoured, but unmarked
secrets can be captured; upstream payload/queue sizes are not hard-bounded.
The picker queries previews with a two-second deadline, validates the
numeric ID against its snapshot, releases the lock FD before restore and
leaves clipboard unchanged on cancel.
Area screenshots freeze the screen with `still` before `slurp` selection so
hover menus remain visible; `Print` captures immediately without freezing.
Cancel or capture failure leaves the existing clipboard unchanged.

Herdr 0.9.5 lacks a first-class OSC 52 preference (upstream #6035).
A private PATH shim rejects only the exact stock Herdr native wl-copy call
on Jay; normal pane callers are unaffected. Herdr then uses its built-in
OSC 52 fallback. Alacritty permits writes only, with no terminal-initiated
reads. Keep stock derivation/substitution; remove the shim when upstream
supports backend selection. SSH already prefers OSC 52 upstream.

Jay loads Adwaita 24 from a store-backed Xcursor path before launch;
do not disable hardware cursor. Fcitx5 starts via the privileged Jay hook
after D-Bus environment import and clipboard. Mozc UT stays available.
After switching, restart Fcitx5 with Logo+Ctrl+I. In `fcitx5-configtool`,
add Karukan and move it immediately after the keyboard entry to use it
with Logo+I. Check `fcitx5-remote -n` while active. The first use downloads
the model and tokenizer from Hugging Face in the background. Kana and
dictionary conversion work while waiting. Move Mozc back to restore it.
QT_IM_MODULE=fcitx is scoped to Jay; native GTK text-input-v3 is preferred.
Keep dictionaries;
if needed, check fcitx5-configtool, fcitx5-diagnose, fcitx5-remote and
fcitx5-remote -n. Test GTK fallback with GTK_IM_MODULE=fcitx on a new app.

After approved boot, smoke-test launcher modes and reload, 20 clipboard
open/cancel cycles, multiline Japanese/JSON, long SHA, screenshot restore,
hover-menu capture with Super+Shift+S and Esc cancellation,
Zex/Skwir copy/move/trash, .osz/.osk import, ordinary ZIP, USB/network shares, dua i and lg.
In a focused fresh Alacritty, outside then inside a Herdr pane:

```sh
printf '\033]52;c;%s\a' "$(printf 'Herdr clipboard 日本語\nsecond line' | base64 -w0)"
```

Paste into Firefox; compare both lines, repeat Herdr mouse/keyboard copy
locally and through the real remote route, then restore via Super+V.
A success toast is not delivery proof. Do not terminate existing agents;
inspect focus/policy and selection before changing privileges. Nested
multiplexers must independently support OSC 52 forwarding.

## Audio acceptance

Use direct RTKit and the scoped osu! audio policy. Close osu!, VC and video clients before an approved switch.
After applying the configuration, restart PipeWire-Pulse.
Relaunch affected clients. During play, verify data loops at RR/20,
sink H0, driver Q64, and follower 441.
Test Discord-only / osu! exit / restart graph lifecycle, capture graph,
40-minute ERR deltas, audible continuity and pacing. Roll back generation
and restart affected processes on regression. The portal remains available for other uses.

## Presentation acceptance and rollback

After separately approved activation, relaunch osu! through `osu-lazer`.
Verify effective eDP-1 variant2, the process environment, XRGB8888 Y_TILED
(without CCS), actual Direct Scanout and steady ~480 successful async flips/s
(DRM flags 0x203). The setting and Draw count alone are insufficient. Use the same
fullscreen map, native mode, OpenGL and Limit8x. Verify ordinary desktop,
other fullscreen clients, Discord/IME, audio and thermal behaviour; variant2
can attempt unsupported async flips and fall back to sync. Reject material
regressions, EINVAL loops for osu!, or loss of Direct Scanout. Restore
`tearingMode = null` and `disableIntelCcs = false` together (or use the
previous generation) and relaunch/reload; for immediate session rollback use
`jay randr output eDP-1 tearing set-mode variant3` and restart osu! without
`noccs` using the prior launcher. Do not disable synchronization or change
kernel parameters. Host activation is not implied by Git or CI.

## Measurement procedure

For A/B: disconnect external displays; verify actual mode, renderer and
native Wayland, same map/mods/skin/peripherals/power/thermal/background
apps, no capture or overlays. Record actual rate/quantum, Direct Scanout
and async flip separately, Draw/Update frequency, p95/p99 frame times,
per-node ERR delta, input feel and temperature. Jay Control Center
Visualize Compositing/debug log; Gamescope DRM logs. Disable instrumentation
during timing runs. Physical latency requires independent instrumentation.
Record missing telemetry as unknown rather than PASS. Reject missing workspaces for daily
desktop, unsafe close/exit, native fullscreen/input/audio failure or material
pacing regression. Gamescope is a probe only.

For the idle-memory measurement, close foreground applications after five minutes.
Take three samples at 30-second intervals over SSH from neko7:

```sh
ssh neko5 'python3 /home/tenzyu/.nixfiles/scripts/desktop/memory-snapshot.py'
```

Use actual checkout path. PSS covers readable processes only; distinguish
effective used (MemTotal − MemAvailable) from non-cache residual.
Do not drop caches or manipulate watermarks. Gamescope has no equivalent empty desktop idle state. Compare against a matched baseline.

CI checks both profiles, parsed TOML, audio and identity invariants,
selected package builds and offline routing. It does not prove KMS,
physical latency, audio, IME, permission delivery, memory or host acceptance.

## Demand-driven desktop

See the [capability-path audit](../memory/neko5-capability-paths.md) for
per-layer ownership, evidence and remaining removal gates.

Keep IME, Tailscale, audio,
clipboard history and Jay process separation. I/O PSI is retained as
telemetry, not an optimization gate for the known Jay interaction.

From the desktop user's reviewed nixfiles checkout:

```sh
just desktop-paths > paths-idle.json
just desktop-audit > before.json
```

For optional scheduler tracepoint counts, run

```sh
just desktop-audit-wakeups > before-wakeups.json
```

The audit is read-only (sudo is needed for complete smaps access). The default scheduler interval is ten seconds; pass 1..300 to change it.
It reports PSS/USS/RSS/anonymous/swap PSS, per-cgroup memory, matched
thread CPU ticks and context switches, hierarchical cgroup cpu.stat and
memory.stat, system CPU/context switches, PSI, and loaded system/user
services, sockets, timers and paths with activation relationships.
Schedstat wakeup accounting is included only if already enabled;
the optional perf tracepoint counts are system-wide, not per-cgroup.
The wakeup recipe resolves perf before sudo without adding a resident service
or requiring perf in root's PATH. If either event is missing, unsupported,
partially scheduled or perf fails, the recipe exits nonzero rather than
returning an ordinary audit. The normal audit needs no perf.
Schema 4 separates matched-thread cgroup deltas (with explicit switch
coverage) from stable non-root cpu.stat deltas and system /proc/stat ticks.
Only the latter non-root usage counters retain CPU charged by short-lived
tasks; endpoint thread deltas do not. Current/booted generation paths are
null when missing, and online CPU IDs and tick units are recorded.
Missing counters, inaccessible units and task churn are explicit.
The audit also reports observed AF_UNIX peer relationships and selected
D-Bus name registrations. Missing peers or names do not prove non-use.
Unit transition times are not end-to-end application readiness.
Do not sum hierarchical cgroup counters with ancestors; do not divide
non-root execution-runtime counters by root cpu.stat (global per-CPU
accounting). Do not equate context switches with wakeups. Do not use one capture as an atomic
snapshot. Audit work is included; compare identical capture procedures.
Do not share unreviewed output; process argv and environment are omitted.

Take three matching captures after a five-minute settling period with
foreground applications closed. Compare PSS, anonymous PSS, kernel memory,
and CPU/context-switch deltas; do not infer savings from RSS alone.
Then repeat after exercising file selection, clipboard and screencast.
A Firefox-present sample is a workload sample, not a clean idle baseline.

Network and file services are shared by the daily and Gamescope configurations. Do not switch networking over SSH.

- **iwd:** iwd owns Wi-Fi association and IP configuration; dhcpcd is
  restricted to Ethernet names matching en* or eth*. Keep resolvconf,
  the existing configured nameservers, Tailscale, SSH firewall admission,
  IME and audio. Super+N opens iwmenu via Rofi; the shell alias wifi opens
  iwctl. No tray daemon is added. NixOS's iwd D-Bus policy must allow the
  existing admin user; never loosen the system bus policy for all users.
  Configure iwd credentials through iwctl in the local VT; do not export passwords to logs, argv or the Nix store. Verify
  scan/selection, hidden and saved networks, password masking, cancellation,
  reconnect after suspend, Ethernet preference, IPv4/IPv6, DNS and MagicDNS,
  tailnet SSH both directions, and cache/remote builds. Captive portals,
  enterprise EAP and unusual interface names require explicit validation.
- **no GVFS:** the GVFS service/activation registration is disabled.
  MIME, menus, Zex, Ark, udisks2 and the existing GTK FileChooser remain.
  Verify file opening, osu beatmap/skin associations, removable media,
  chooser recent files, trash and any remote URI usage during acceptance.
  If any required capability regresses, boot the previous known-good generation.

Static host-policy
assertions and successful derivation evaluation are not physical UX,
network, KMS, latency or audio acceptance. Preserve the original
screenshot freeze/cancel/clipboard semantics: Jay v1.15.1 has a native
whole-compositor screenshot command but it is not yet proven equivalent
to the existing output/area pipeline. Jay v1.15.1 starts its portal in
start_compositor before configuration; changing D-Bus activation alone
does not remove this eager process. Retain ScreenCast/RemoteDesktop and
permission isolation until a tested upstream-compatible opt-out exists.

Transcript receiver lifecycle is owned by [tenzyudotcom](https://github.com/tenzyu/tenzyudotcom), not nixfiles. Preserve the archive and pairing token.

## Native applications

Skwir (minimal, including its archive worker), zex, tty7, Quiet.md,
Aviary and Sysman are parallel, independently selectable Home Manager
features on neko5. Skwir uses its official minimal release binary and
the matching upstream Home Manager module (settings, checkSettings,
mutableSettings, defaultFileManager and fileChooser). No Cargo build
is required. Aviary uses the official Linux release binary, with the
upstream Google OAuth registration when supplied by its release CI. Optional
portal registrations stay disabled. Other packages use official release
artifacts, with Zex extracted as a native executable. See
[Local package lifecycle](local-packages.md).
No skwird indexer is enabled.
No upstream installer or FileChooser portal is installed. Launch from
Rofi or run the executables directly (`skwir`, `zex`, `tty7-app`,
`quiet_md`, `aviary`, `sysman`). Zex is selected as the default directory handler through its native desktop
entry; Skwir is available without taking over directory or portal ownership.
GVFS is disabled on neko5. XDG menus and the shared MIME resolver remain available for xdg-open.
The osu-lazer feature installs a shared-mime-info XML package and declares
its own .osz/.osk defaults and desktop entry (`osu-lazer %F`). Home Manager
builds the MIME database into the profile; ZIP archives keep their own type.
Ark remains an independent archive utility. Other desktop entries retain
their existing MIME policy.

Sysman records nothing until explicitly started. Run
`systemctl --user start sysmand.service` before opening Sysman, and
`systemctl --user stop sysmand.service` when finished. Use that unit as
the sole collector; do not launch a second sysmand or enable the upstream
service. The unit is not pulled in by a target and does not use the root
helper. It samples at a five-second base interval, process/cgroup data
every 15 seconds, and hwmon every 30 seconds, without forced crash-log
fsync. Inspect the journal for permission errors. No new privileged Jay
client or system service is granted. tty7 manages its own session server
on demand; do not run the same agent workload in Herdr and tty7 during
comparative measurements. Disable in-app updates where offered; use Nix
generations to update the immutable packages.

Application acceptance:

- Verify each GUI launches under native Jay with Xwayland disabled,
  including Japanese fonts, Fcitx5, clipboard and reopen/close behavior.
- Skwir/zex: use a disposable directory to test copies, moves, trash,
  archive extraction, hidden files, symlinks and opening a file.
  Check `xdg-mime query default inode/directory` and the existing skin
  association are unchanged; verify the GTK FileChooser.
- tty7: verify shell, agent state, keybindings, OSC 52, detach/reconnect,
  SSH host verification and session recovery.
- Quiet.md: use a disposable Markdown vault for round-trip and IME testing;
  do not import the production vault yet. Aviary: use a test account to
  check IMAP/SMTP, keyring, offline mail, send/retry and OAuth as required.
- Sysman: verify Intel i915 metrics against procfs/DRM fdinfo; compare
  idle CPU, PSS, PSI, I/O and GPU usage with the collector stopped versus
  running. Confirm it remains stopped on a fresh login until requested.
- Count associated server processes and GPU allocations, not GUI RSS alone.

Build the focused package/desktop checks:
`nix build --no-link .#checks.x86_64-linux.validation`.
Stop sysmand and close affected applications before disabling a feature; preserve user data, databases and keyring entries.

## Kernel experiments

On neko5 use `just switch`. The operator selects the direct Zen derivation
from the registered system plan and requests its image and modules together
on neko7 before the rest of the system. A store hit needs no compilation.
On a cold build Kbuild uses the [shared thread count](../../scripts/kernel/cache.nix) when enough CPUs are available
and the caller has not requested the two-core CI profile. The dedicated
request has one kernel root. Other prerequisites and unrelated builds still
use the daemon's job limits. `just kernel build` is optional on neko7.

The daily kernel omits the discrete GPU families, Xe, InfiniBand, ATM,
CAN, FireWire and TV/radio/SDR drivers. It keeps UVC, vmlinux BTF and
DWARF, omits split module BTF and compresses modules with Zstd. Module
type tracing may be limited.

See [the hardware profile](neko5-kernel-profile.md) for scans, config diffs, boot verification and the cache probe.

The daily config runs the kernel's localmodconfig filter against
[neko5 module names](../../modules/00-hosts/neko5/neko5.modules), then
resolves dependencies with olddefconfig. The builder never samples its
own devices. [The host module](../../modules/00-hosts/neko5/performance.nix)
keeps Kconfig families for hotplug, recovery and development, checks required
symbols before compilation, and checks all observed names against installed
modules and built-ins before activation. Keep the manifest sorted and
review additions after testing new peripherals. A module name alone cannot
enable a driver missing from the starting config.

Choose the neko5-recovery specialisation from the boot menu to use the
stock nixpkgs Zen kernel with its broader driver selection. The daily PDS
settings, inventory filter and compiler cache apply only to the daily kernel. Keep the known-good
generation until boot, suspend, USB and recovery media are tested. The
specialisation follows future nixpkgs updates, so it does not pin a binary.

The target compiler uses ccache with a private local cache and a file
backend. Additional boot.kernelPatches start from a private decoded copy
of the compact baseline seed. Nix may build that baseline on a cache miss.
On neko7 the [producer](ci-validation.md) keeps verified local entries
across configurations. The daemon maps these read-only for baseline
builds. A fresh local cache receives hits and misses. Only entries in
that build's local cache are eligible for export. The 1 GiB transport
limit applies after encoding. For the [read-only file backend](https://ccache.dev/manual/latest.html#_remote_storage_backends),
export prioritizes keys absent from the shared index, then recent hits.
This targets better coverage across successive promotions when the budget binds.
A standalone seed can omit older hits. Compare `new_keys` in the export
log with remote hits and cacheable misses in the next build.
Inspect the [kernel profile](neko5-kernel-profile.md)
for retention, diagnostics and rollback.

On neko7, `just kernel lab sched` builds the scheduler and
`just kernel lab full` builds an experimental image and modules.
`just kernel lab bench` times five objects across three empty local caches,
requires hits on each seed handoff and compares hashes.
The sched and full targets request the selected seed with compilation disabled and keep their
own cache under `$XDG_CACHE_HOME/nixfiles/kernel`. The lab uses the pinned
source without Nix packaging patches. Compiler flags and paths affect reuse.
It never installs or publishes outputs.

#### Full warm build on neko7

Run `just kernel warm` on the host with an idle producer and enough space
for a full kernel build. The [driver](../../scripts/kernel/warm.sh) obtains
the reference image, modules and seed first. It can build the reference
if absent. It always runs one full replay, then one more with ccache
logging if there were cacheable misses. It never activates the result.

The [replay](../../scripts/kernel/warm.nix) pins the reference derivation
and uses its decoded seed as the sole read-only backend. A unique run ID
forces Kbuild even after a previous measurement. A Nix store hit would
skip compilation. [Nix rebuild](https://nix.dev/manual/nix/stable/command-ref/new-cli/nix3-build.html)
compares existing outputs including the history-dependent seed.
This replay instead checks the config, bzImage, System.map and every
installed in-tree module against the reference. A mismatch fails the run.

The first report records seconds from preBuild to postBuild and separately
the postBuild work including seed export. Setup, configuration, installation
and verification are outside those timers. Counters include ccache calls
from setup through postBuild. Direct and preprocessed hits sum to the
numerator. Remote hits overlap them. The denominator excludes uncacheable
calls. Record the load and repeat before comparing revisions.

The optional trace uses [ccache logging](https://ccache.dev/manual/4.14.html)
and reports its own counts. A missing result named by a retained manifest
is evidence of an incomplete pair. Two absent keys alone cannot establish
eviction. A different result calls for comparing compiler inputs. A result
present despite a miss calls for checking the backend and entry integrity.
The trace must account for every cacheable miss. Only the summary enters
the report output. Keep these experimental outputs out of publication.

#### One-symbol incremental Kbuild on neko7

Run `just kernel warm incremental` on an idle neko7 with room for two full object
trees and private caches. Save the printed report path. The [experiment](../../scripts/kernel/incremental.py)
uses the warm replay's locked kernel, read-only snapshot, make flags and goals.
Only the report is useful. No test kernel is installed, activated or published.

| Pass | Output tree | Question |
| --- | --- | --- |
| fresh_a | Empty before configure | Where does the warm build spend time? |
| noop_a | Retain A | What does Make redo with no edits? |
| incremental_b | Retain A, set PANIC_TIMEOUT from 0 to 1 | Which actions survive dependency checks? |
| fresh_b | Empty at the same absolute path, same B config | Did reuse preserve the outputs? |

Both B passes start with empty local compiler caches. Only the output tree
differs by design. Report `seconds` for make and add `config_seconds` for
B including olddefconfig and kernel.release. File hashing is outside these
intervals. Run multiple times and retain the ranges. Fixed order, Linux
page cache and concurrent work can bias the comparison. A fresh output
tree still uses the same source and compiler snapshot.

[fixdep](https://github.com/torvalds/linux/blob/master/scripts/basic/fixdep.c)
tracks CONFIG tokens in prerequisites. Kbuild also checks saved commands
and newer inputs. Keep .cmd files, generated headers and mtimes together.
On this profile kernel/panic.c reads the symbol and IKCONFIG embeds the
config through kernel/config_data.gz. Require exactly one changed config
line, changed panic.o, configs.o and image, and matching A/no-op and B/B
SHA-256 manifests for those files, System.map, Module.symvers, modules.order
and all selected raw .ko files. This catches stale outputs like those
studied in [Detecting Incorrect Build Rules](https://www.cst.cam.ac.uk/~acr31/pubs/licker-buildrules.pdf).
The result applies to this edit only.
The 7.3.8 include/linux/panic.h comment names CONFIG_PANIC_TIMEOUT.
Even comments count for fixdep, so expect potentially broad invalidation.
Look for include/config/PANIC_TIMEOUT in the newer prerequisites. Use `just kernel warm` for installed files.

The [upstream timing series](https://lkml.iu.edu/hypermail/linux/kernel/2611.0/11922.html)
separates full, incremental and no-op builds on different hardware and configs.
Its speedups do not predict this kernel. Linux 7.3.8 runs the Rust submake
inside prepare before the main object traversal, even on a direct-hit C build.
The [upstream parallel Rust proposal](https://lkml.iu.edu/hypermail/linux/kernel/2611.3/01051.html)
moves those dependencies to consumers. It also handles generated exports,
external modules and documentation. Do not simply delete the prerequisite.

- `spans` contains start and end offsets in seconds around recursive make
  recipes in the experimental source. Check the rust interval before objects,
  then vmlinux_a (archive), vmlinux_o (relocatable link), modpost, vmlinux
  and modfinal. Subtract start from end within each pair. Overlapping pairs
  must not be summed. The markers leave the recipe commands unchanged.

- `mean_cores` divides child user plus system CPU seconds by wall seconds.
  Compare with the job count. Only fresh_a samples Linux threads
  in Make's process group roughly every 100 ms, grouped by process name. R includes runnable tasks,
  D indicates uninterruptible sleep. Short jobs can disappear between samples.
  These counts estimate concurrency, not CPU shares or disk wait times.
- `events` records seconds when selected Kbuild messages arrived. Use them to
  locate linking, kallsyms, BTF and compression. Concurrent work overlaps.
  A message does not prove a job finished or identify the critical path.
- `actions`, `reasons` and `cc_targets` use Kbuild V=2 messages. Compare
  incremental_b with noop_a before attributing a rebuild to the symbol.
  The report limits CC examples to 32 per pass and lists the 20 most frequent
  newer prerequisites for incremental_b using up to three trailing path parts.
  `ccache` counts are per make invocation, excluding configuration.
  Use the unprofiled `just kernel warm` run for baseline latency.

On neko5, save `just kernel inventory > ~/neko5-docked.json` with the
tablet, keypad, camera, microphone, Ethernet and hub attached. Repeat after
resume, on Wi-Fi and with recovery media. Keep these snapshots outside Git.
Review only the names with `jq -r '.loaded[]' ~/neko5-*.json | LC_ALL=C sort -u`.
To compare the union against an unpacked module output, run

```bash
python3 scripts/kernel/inventory.py --compare "$modules"/lib/modules/* ~/neko5-*.json
```

Missing modules fail the comparison. A clean result only covers observed
modules. Check initrd drivers, root and boot filesystems, display, audio,
input, networking and suspend on hardware before further reductions.

On an active neko5, `just kernel latency 20` temporarily substitutes a PM QoS
request for the daily service. Supported values are 5, 20, 100 and 2000 µs.
Other clients can lower the effective value. Ctrl-C restores the service.
After a forced kill, run `sudo systemctl start neko5-cpu-latency.service`.
For a one-boot PDS comparison append `sched_pds_sleep_credit=0` in the boot
loader. The next ordinary boot restores the compiled default. This Zen
version selects the PDS base slice at compile time.
