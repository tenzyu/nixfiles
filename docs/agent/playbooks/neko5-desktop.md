# Check changes to the neko5 desktop

Use the [desktop cookbook](../../human/cookbook/neko5-desktop.md) for staging, recovery, audio and presentation tests.
Obtain approval before activation or reboot. Evaluation cannot verify hardware, networking, KMS, latency or audio.

Before switching after nixpkgs updates, compare `nix store diff-closures OLD NEW`.
Jay, Firefox, Steam, Discord, Protontricks, Prism Launcher's JDKs and the osu! and Proton RTSP flakes share nixos-unstable.

## Update osu! lazer

Run `nix flake update osu-lazer` independently of nixpkgs. Review `flake.lock`.
Activation updates the official AppImage. Jay, Gamescope and SplitCast use
[`osu-lazer`](../../../modules/features/gaming/osu-lazer.nix) from [repinek](https://github.com/repinek/osu-lazer-flake).
Game settings stay writable.

## Source ownership and performance policy

Check [host](../../../modules/hosts/neko5/configuration.nix), [hardware](../../../modules/hosts/neko5/kernel/performance.nix), [Gamescope](../../../modules/hosts/neko5/desktop/gamescope.nix) and [audio](../../../modules/hosts/neko5/audio/) values with `just inspect` or `nix eval`. Verify runtime separately.

Preserve scoped osu! ALSA negotiation, RTKit, thermal protection, native Direct Scanout,
independent USB capture and reclaim policy. Require evidence for global quantum overrides,
manual RT promotion, forced GPU clocks or another governor. Measure before changing
native flip margin or i915 FBC/PSR/DC/DDB policies. sysctl and zram cannot establish frame-time gains.

Match writable fullscreen, OpenGL, embedded OTD and Limit8x settings across runs.
After reboot verify firmware and rate control. HuC authentication targets hardware encoding
without forcing GuC submission or OBS Low Power Encoding.

Keep Firefox capability detection regardless of installed GPU packages.
Upstream [visibility policy](https://github.com/mozilla-firefox/firefox/blob/FIREFOX_161_0_RELEASE/docshell/base/CanonicalBrowsingContext.cpp#L2077-L2103) and [renderer trimming](https://github.com/mozilla-firefox/firefox/blob/FIREFOX_161_0_RELEASE/gfx/webrender_bindings/RendererOGL.cpp#L382-L399) explain this revision only. Measure memory savings separately.

## D-Bus activation ownership

Declare each provider in its owner's `services.dbus.packages`.
Keep nixpkgs#549241 compatibility local to neko5. Never restore implicit profile discovery.

```sh
just check neko5-dbus-activation-contract
```

Standard validation uses a fixture. The system build compares real NixOS outputs
against the old profile by bus and D-Bus Name, excluding filenames and independent user/XDG files.
Reject duplicates, omissions, policy loss or changed definitions.
After switching, reboot and compare `journalctl -b -t dbus-broker-launch`.
Test portals, IME, Wi-Fi, RTKit, GameMode and Secret Service.

## Runtime closure

Keep Steam and GameMode daily. Exclude Parsec XWayland launcher, xclip and Steam Gamescope session/helper.
Reserve Gamescope and Xwayland server for comparison. Native apps may pull X11 libraries.

```sh
just closure-audit > closure.json
just closure-why
```

Compare realised dependencies transitively. Count each NAR once.
NAR size cannot predict resident memory or GC disk savings.

## Check Jay bindings and scopes

```sh
just realise nixosConfigurations.neko5.config.system.build.toplevel
just check jay-config-schema
```

After approval and fresh local login on the new generation, first verify workspaces,
launcher, IME, clipboard, audio and games. Reject conflicting keys across modes,
core, workspaces and integrations. Keep one owner per application argv.
Avoid extra bars, polling, timers or daemons.

Keep local VT `start-jay`. Avoid a second session manager. Jay 1.15.1 controls logind and
[upholds the graphical session target](https://github.com/mahkoh/jay/blob/v1.15.1/src/user_session.rs).
Reuse [app2unit](../../../modules/features/desktop/app2unit.nix) slice and prefix
`local.app2unit.scope` across Jay, Rofi, custom terminals and weight selection.
Disabling app2unit must preserve launches without prefix or helper.
Preserve D-Bus, portal, clipboard, IME and compositor startup.

- Expect active from `systemctl --user is-active graphical-session.target`.
- Launch Firefox and osu! by shortcut. Change and restore one weight independently.
- Test Rofi run/drun including Terminal=true, custom terminals, exit/relaunch, clipboard and IME.
- Quit Jay. Scoped apps and graphical session must end. Unrelated SSH must survive.

These tests establish behavior only.

## Check clipboard delivery

After approved boot, smoke-test launcher modes and reload, 20 clipboard
open/cancel cycles, multiline Japanese/JSON, long SHA, screenshot restore,
hover-menu capture with Super+Shift+S and Esc cancellation,
Zex/Skwir copy/move/trash, .osz/.osk import, ordinary ZIP, USB/network shares, dua i and lg.
Run this in a fresh focused Alacritty outside, then inside, a Herdr pane.

```sh
printf '\033]52;c;%s\a' "$(printf 'Herdr clipboard 日本語\nsecond line' | base64 -w0)"
```

Paste both lines into Firefox. Test Herdr mouse and keyboard copy locally and over
the actual remote route. Restore with Super+V and verify delivery beyond the toast.

Jay v1.15.1 whole-compositor capture differs from frozen selection. Before replacing
either, compare freeze, resolution, cursor, color, multiple outputs and clipboard
after failure or cancellation. start_compositor starts the portal before configuration
regardless of D-Bus activation. Keep ScreenCast, RemoteDesktop and permission isolation
until an upstream-compatible opt-out passes tests.

## Test native applications

Run `just check`. Use [official releases](../../human/cookbook/local-packages.md) and extract native Zex.
Match the `skwir-base` executable and archive worker to upstream Home Manager
(settings, checkSettings, mutableSettings, defaultFileManager, fileChooser).
Skip Cargo, skwird, installers and FileChooser portal installation. Keep optional portal registrations disabled.
Use Aviary's Linux release and Google OAuth registration when release CI supplies it.

Check .osz/.osk defaults (`osu-lazer %F`) in Home Manager's MIME database.
Preserve ZIP typing, standalone Ark and other MIME policies.

- On native Jay without Xwayland, test GUI launch, Japanese fonts, Fcitx5, clipboard, close and reopen.
- In disposable Skwir/Zex directories, copy, move, trash, extract archives, check hidden files
  and symlinks and open files. Verify GTK FileChooser, unchanged skin association and
  `xdg-mime query default inode/directory`.
- Test tty7 shell, agent state, keybindings, OSC 52, detach/reconnect, SSH host verification and recovery.
- Test Quiet.md round trips and IME in a disposable vault. Avoid production imports.
  Use an Aviary test account for IMAP/SMTP, keyring, offline mail, send/retry and required OAuth.
- Check Sysman i915 against procfs/DRM fdinfo. Compare idle CPU, PSS, PSI, I/O and GPU
  with and without collection. Expect no collection until requested after fresh login.
- Count server processes and GPU allocations alongside GUI RSS.

## Measurement procedure

Disconnect external displays. Verify mode, renderer and native Wayland.
Match map, mods, skin, peripherals, power, temperature and background apps.
Disable capture and overlays. Check Jay Control Center Visualize Compositing,
Jay debug logs or Gamescope DRM logs. Disable instrumentation during timing runs.

Record rate and quantum, Direct Scanout and async flips separately, Draw/Update frequency,
p95/p99 frame times, per-node ERR deltas, input feel and temperature.
Physical latency requires independent instrumentation. Mark missing data unknown.
Reject unsafe exits, native fullscreen, input or audio failures, material pacing regressions
and missing daily workspaces. Gamescope remains experimental.

After five minutes close foreground apps. For idle memory, sample three times
30 seconds apart from neko7 over SSH.

```sh
ssh neko5 'python3 /home/tenzyu/.nixfiles/operations/desktop/memory-snapshot.py'
```

Use the actual checkout path. PSS covers readable processes only. Separate effective used
(MemTotal − MemAvailable) from non-cache residual. Leave caches and watermarks alone.
Match baselines. Gamescope lacks an equivalent empty desktop.

## Audit desktop activity

Keep IME, Tailscale, audio, clipboard history and Jay process separation.
Use I/O PSI only as telemetry given the known Jay interaction.
Run as the desktop user from a reviewed checkout.

```sh
just jay-audit
just desktop-audit 10
```

The sampler drops privileges for session-user Jay JSONL queries. Check missing displays
or queries. Audits omit automatic traces, tree dumps, keystrokes, clipboard contents,
argv and environment. Review device and unit IDs before sharing.

```sh
just desktop-paths > paths-idle.json
just desktop-audit > before.json
```

Optionally count scheduler tracepoints.

```sh
just desktop-audit-wakeups > before-wakeups.json
```

Read-only audits need sudo for complete smaps. Set the scheduler interval to 1..300 seconds (default 10).
Check schema 4 flags for missing counters, inaccessible units and task churn.
Missing current/booted generations appear as null.

- Separate matched-thread CPU ticks and switches with coverage, stable non-root cpu.stat
  deltas and system /proc/stat ticks and switches. Only non-root cgroup usage retains
  short-lived tasks. Never sum cpu.stat or memory.stat with ancestors or divide
  non-root runtime by root cpu.stat (global per-CPU accounting).
- Distinguish switches from wakeups. Enable schedstat beforehand. Only optional system-wide
  wakeup counts require perf, resolved before sudo without a daemon or root PATH dependency.
  Missing, unsupported or partially scheduled events and perf errors fail the recipe.
- Inspect loaded system and user services, sockets, timers, paths and activation links.
  Transition times cannot prove readiness. Absent AF_UNIX peers or selected D-Bus
  registrations cannot prove non-use.

Captures include audit work and are non-atomic. Close foreground apps, settle five minutes
and take three matched captures. Compare PSS, anonymous PSS, kernel memory and CPU/context-switch
deltas. RSS alone cannot establish savings. Repeat after file selection, clipboard and screencast.
Classify Firefox samples as workload.
