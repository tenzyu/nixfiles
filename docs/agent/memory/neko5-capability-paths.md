# neko5 capability-path audit

Compare daily use with Gamescope on neko5.

| Capability | Compatibility and evidence |
| --- | --- |
| Wi-Fi | Verify iwd association and IP via iwmenu/Rofi and iwctl, including wheel access, EAP, reconnect, DNS and captive portals. Reject competing managers. |
| Ethernet, DNS, Tailnet | Keep dhcpcd Ethernet-only to avoid duplicate Wi-Fi DHCP. Preserve shared resolvconf arbitration, glibc NSS/nsncd, tailscaled TUN/routing and SSH/firewall policy. |
| Display and games | Jay runs native Wayland (DRM/KMS, GPU, evdev) without Xwayland or XWayland-only Parsec. X11 libraries cannot establish server use. Preserve osu!lazer tearing, mode, scanout, tablet/input and graphics policy. |
| Clipboard history | Require ext-data-control-v1 without a bridge. Preserve SQLite schema, MIME, secret hints and CLI. Exercise normal and PRIMARY restore, FD transfer and another commit after excluding secrets. |
| Clipboard ownership | Keep wl-copy or cclip ownership after application exit. Never overwrite history with an empty selection. Test native OSC 52 through Alacritty before removing Herdr's private PATH shim (#6035). |
| Screenshots | Print defaults to Jay PNG capture and wl-copy. Keep grim full capture and still/slurp/grim frozen selection pending physical parity. Avoid persistent helpers and polling. |
| Audio | Keep socket activation, PipeWire, pipewire-pulse, ALSA plugins, WirePlumber, RTKit and osu! policy. Check Pulse socket peers under Firefox, Discord, osu!, Steam and OBS. Linkage cannot establish use. Require equivalent native paths for every supported workload before removal. |
| Files | Verify GVFS services and activation packages are absent. Preserve XDG MIME associations (Zex, Ark, osu!), chooser and udisks2 volumes. Test remote URIs, trash and recents on hardware. Roll back if needed. |
| FileChooser | Skwir v0.9.1 offers only OpenFile/SaveFile/SaveFiles. Keep GTK/dconf and sandbox document grants pending GTK/Qt/browser tests through org.freedesktop.portal.Desktop and document/permission stores. |
| ScreenCast and RemoteDesktop | Require authorized Jay streams in browser, OBS and Discord. Raw capture bypasses consent. See [startup causes](neko5-service-lifecycle.md#gtk-and-jay-portals-two-separate-eager-start-causes). |
| Secrets and SSH | Preserve unlock, consent and credentials. Inspect names and socket peers without tracing auth. Prove replacement signing for each consumer before [agent removal](neko5-service-lifecycle.md). |
| IME | Keep verified privileged Fcitx5/Mozc startup on Jay/Wayland until equivalent input works. Preserve GTK text-input-v3, Qt fcitx, dictionaries, preedit/commit and candidate window. |
| Launch | Replacing app2unit for Jay/Rofi requires equivalent systemd scope ownership, cgroup policy, activation environment, termination and desktop entry handling. |
| Transcript archive | tenzyudotcom owns loopback receiver socket activation. nixfiles does not own the archive. Live deployment and Node 22 validation remain pending. |

## Reproducible evidence

Use the reviewed checkout on neko5. Exclude the isolated neko7 worker.

```sh
just desktop-paths > paths-idle.json
just desktop-audit 30 > idle-01.json
just desktop-audit-wakeups 30 > idle-wakeups-01.json
```

desktop-paths inspects selected filesystem AF_UNIX endpoints and reciprocal inodes via ss, plus D-Bus ownership and activatability. It neither connects to observed audio/Wayland/agent sockets nor captures payloads. Output excludes arbitrary paths, argv, environment, clipboard contents and secrets.

Short-lived, unnamed or custom-path connections may escape detection. Ownership cannot identify callers. SOCK_DIAG warnings and inaccessible buses degrade evidence. Missing observations cannot exclude use.

Sample during browser media, Discord voice/share, OBS capture, osu! audio, Steam, open/save, unlock/SSH and clipboard restore. Match workload, generation, apps, settings, duration and thermal state. Take three or more settled idle samples. With tracepoints use locked-perf wakeups, which fail if either event is uncountable.

InactiveExit → ActiveEnter cannot establish readiness (Type=simple). Time cold and warm requests to first useful result (chooser, audio, connection or archive acknowledgment). I/O PSI is telemetry only. Keep the previous boot generation and Wi-Fi credentials. Switch networking from local VT only, never SSH.

## Source references

- [cclip 3.3.1](https://github.com/heather7283/cclip/tree/3.3.1), daemon
  `src/cclipd/wayland.c`, restore `src/cclip/actions/copy.c`, Meson protocol generator.
- [Jay v1.15.1](https://github.com/mahkoh/jay/tree/v1.15.1), `wire/ext_data_control_device_v1.txt`,
  `src/ifs/ipc/data_control/ext_data_control_device_v1.rs` and shared
  `private::logic`, compositor/portal startup.
- [Wayland protocols](https://gitlab.freedesktop.org/wayland/wayland-protocols):
  staging/ext-data-control/ext-data-control-v1.xml from the locked Nix package.
- [Skwir v0.9.1](https://github.com/skwir-org/skwir/tree/v0.9.1),
  tools/package/linux/skwir.portal and crates/platform/src/chooser.rs.
- [XDG Portal routing](https://flatpak.github.io/xdg-desktop-portal/docs/portals.conf.html).
- [iwd D-Bus permissions](https://wiki.nixos.org/wiki/Iwd);
  [iwd configuration](https://man.archlinux.org/man/iwd.config.5).
- [Herdr #6035](https://github.com/herdrdev/herdr/issues/6035).
- [Jay Book decision record](jay-book-native-design.md) and [operation procedure](../../human/cookbook/neko5-desktop.md).

Nix reproduces static contracts and synthetic tests. Build and test on neko5 for outstanding before/after PSS, USS, anonymous memory, CPU, wakeups, activation latency and gameplay evidence. Assume neither gains nor complete removal of compatibility layers.
