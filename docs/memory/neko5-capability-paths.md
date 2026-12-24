# neko5 capability-path audit

Verify the daily desktop and the Gamescope comparison on neko5. The table identifies which client behaviors need physical evidence.

| Capability | Client path | Decision and evidence boundary |
| --- | --- | --- |
| Wi-Fi | iwmenu/Rofi or iwctl → system D-Bus → iwd → nl80211/cfg80211/mac80211 → driver | iwd is the association and IP authority; NetworkManager and wpa_supplicant are not selected. Wheel admission, absence of old units/registrations are evaluated. Real Wi-Fi profiles, EAP, reconnect, DNS and captive portal remain physical checks. |
| Ethernet / DNS / tailnet | dhcpcd (Ethernet only) / iwd → resolvconf (DNS arbitration) → glibc NSS/nsncd → resolver; tailscaled → TUN/routing | Keep shared DNS ownership contract, SSH/firewall policy. No duplicate Wi-Fi DHCP. |
| Display / game | osu!lazer / native Wayland clients → Jay → DRM/KMS, GPU, input evdev | Xwayland disabled; XWayland-only Parsec is not selected. Preserve tearing, mode, scanout, tablet/input and graphics policy. Libraries that contain X11 code are not proof of an active X11 server. |
| Clipboard capture / restore | cclipd / cclip → ext_data_control_manager_v1 v1 → Jay seat selection owner → FD transfer; cclipd owns SQLite history, cclip-picker/Rofi | Both C clients use official ext-data-control-v1 XML at build time; no runtime bridge or dual negotiation. Same source version, SQL schema, MIME selection, secret hint and CLI. Ext-only synthetic compositor test covers normal/PRIMARY capture/restore and real FD transfer, secret exclusion followed by another committed entry. Jay's legacy implementation is not removed globally. |
| Clipboard ownership / terminal | wl-copy or cclip copy → compositor; terminal → OSC 52 → Alacritty → clipboard; Herdr private PATH shim | Keep clipboard owner when application exits. Existing upstream Herdr limitation #6035 still justifies its narrowly scoped shim; test native OSC 52 before removal. Do not replace working history with an empty selection. |
| Screenshots | Print → Jay screenshot CLI → Jay capture → PNG → wl-copy; area: still/slurp/grim → frozen interactive capture → clipboard | Native whole-compositor route is default; retain grim full capture and frozen-region semantics until physical tests prove parity. No polling or persistent screenshot helper. |
| Audio playback / capture | native clients → pipewire socket → PipeWire → ALSA/kernel; Pulse clients → pipewire-pulse → same graph; ALSA clients → ALSA PipeWire plugin; WirePlumber, RTKit | Socket activation retained. Observe actual pulse socket peers under Firefox, Discord, osu!, Steam and OBS workloads. Library linkage is insufficient to prove use or non-use. Keep until all supported workloads have equivalent native paths. Do not change osu! audio policy. |
| Local files / open | applications → XDG MIME/desktop association → Zex / Ark / osu! handler → VFS; removable media → udisks2 → block device | GVFS disabled in normal host; verify no service/activation package remains. Preserve MIME, file associations, chooser, removable volumes. Remote URI, trash and recents behavior need real acceptance; rollback if required. |
| FileChooser | GTK/Qt/browser portal client → org.freedesktop.portal.Desktop → GTK backend → filesystem; document/permission stores for sandbox authorization | Skwir v0.9.1 advertises only FileChooser (OpenFile/SaveFile/SaveFiles); cannot replace GTK's other interfaces merely by changing preferred backend. Keep GTK/dconf and document grants pending consumer/interface evidence. |
| ScreenCast / RemoteDesktop | browser/OBS/Discord → XDG portal frontend → Jay backend → PipeWire stream | Not replaceable by screenshot or a raw unmediated capture path; preserve authorization and stream semantics. Jay v1.15.1 eagerly creates its portal process; D-Bus activation settings alone cannot remove it. Need upstream-compatible lifecycle control and real portal tests. |
| Secrets / SSH agent | Secret Service client → session D-Bus → GNOME Keyring; ssh client → gcr/keyring agent socket → key/signature | Preserve unlock, credentials and consent. Inspect acquired names, activatable names and socket peers, do not read secrets or trace authentication payloads. Agent removal needs proof of alternative signing path and actual consumers. |
| IME | GTK text-input-v3 / Qt fcitx module → Fcitx5/Mozc → Jay/Wayland | Keep existing privileged startup, dictionaries, preedit/commit and candidate window. Keep the verified privilege path until an equivalent input path is demonstrated. |
| App launch / lifecycle | Jay action → app2unit → systemd transient scope → application; Rofi | app2unit not redundant until Jay or a direct alternative preserves scope ownership, cgroup policy, activation environment, termination and desktop entry semantics. |
| Transcript archive | client → loopback listener → Node receiver → archive | Separate project tenzyudotcom owns socket activation. No nixfiles ownership of the archive; live deployment and Node 22 validation pending. |

## Reproducible evidence

Run from the reviewed checkout on neko5, not the isolated neko7 worker.

```sh
just desktop-paths > paths-idle.json
just desktop-audit 30 > idle-01.json
just desktop-audit-wakeups 30 > idle-wakeups-01.json
```

The first command observes only selected filesystem AF_UNIX endpoints and
reciprocal socket inodes via ss, plus selected D-Bus name ownership and
activatability. It never connects to the observed audio/Wayland/agent sockets
and never captures protocol payloads. No arbitrary socket path, argv,
environment, clipboard contents or secrets are emitted. It may miss
short-lived, unnamed or custom-path connections; D-Bus ownership does not
identify method callers, and missing observations do not establish absence.
A SOCK_DIAG warning or inaccessible bus means degraded evidence, not zero use.

For each of browser media, Discord voice/share, OBS capture, osu! audio,
Steam, file open/save, credential unlock/SSH, and clipboard restore,
capture paths during the operation. Compare the same workload, generation,
applications, settings, duration and thermal state before/after. Use at
least three settled idle captures; use the locked-perf wakeup recipe when
tracepoint access is available (requested wakeup collection fails explicitly
if either event cannot be counted). Unit transition times (InactiveExit → ActiveEnter) are explicitly
not client-observed readiness: Type=simple is not readiness notification.
Record cold/warm request-to-first-useful-result latencies separately (chooser
visible, audio available, network connected, or archive acknowledgment).
I/O PSI is telemetry only. Retain the previous boot generation and existing
Wi-Fi credentials; use local VT, never switch networking over SSH.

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
- [Jay Book decision record](jay-book-native-design.md) and [operation procedure](../cookbook/neko5-desktop.md).

The static configuration contracts and synthetic protocol tests are
reproducible in Nix. Physical before/after PSS, USS, anonymous memory,
CPU/wakeups, activation latency and gameplay acceptance remain unmeasured
until this generation is built and tested on neko5. No claim of physical
performance improvement or complete removal of all compatibility layers.
