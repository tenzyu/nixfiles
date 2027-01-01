# neko5 desktop invariants

Use the [desktop checks](../playbooks/neko5-desktop.md) and [recovery steps](../../human/cookbook/neko5-desktop.md). Verify every affected workload on hardware before removing a service.

## Jay session

- Daily Jay runs native Wayland without Xwayland. Use the packaged CLI and schema. Generate shortcuts and help from one native TOML map. Never install `config.so`, a status poller or a second session manager. Apply device rules on discovery (`new`) and start clients once on graphics initialization. Reload restores bindings and theme.
- Jay controls its logind session and graphical target. Use `local.app2unit.scope` for Jay, Rofi and terminal launches. Keep activation environment, desktop entries, app.slice, weights and `PartOf=graphical-session.target`. Launch directly when app2unit is disabled.
- Limit privileged socket access to trusted clipboard, capture and IME clients. Restrict locker capabilities by launch tag and authenticate via PAM. Keep Rofi unprivileged.
- Preserve cclip's ext-data-control-v1, SQLite history, MIME, secret hints and wl-copy ownership across exit. Preserve contents on failure. Keep frozen selection until capture parity. Test native OSC 52 before retiring the private shim. Keep hardware cursors, privileged Fcitx5/Mozc startup, personal dictionaries, GTK text-input-v3 and Jay-only Qt fcitx.

## Services

- Keep socket-activated PipeWire and PipeWire-Pulse, ALSA plugins, WirePlumber and RTKit. Preserve Firefox backend selection, scoped osu! ALSA clock and quantum, independent USB capture, Direct Scanout and per-game tearing. Require playback, capture, conferencing, routing and latency tests.
- Keep GTK portal and dconf for settings, pickers, permissions and document grants. Jay owns authorized ScreenCast and RemoteDesktop, including cursors and input. Both frontend and compositor can start backends. Never bypass consent or periodically kill them.
- Keep GCR socket-activated. Preserve PAM unlock and Secret Service. Never add another SSH agent, kill a live agent or delete keys. Verify signing for every consumer.
- iwd owns Wi-Fi and IP. Restrict dhcpcd to Ethernet (`en*`, `eth*`). Preserve resolvconf, nameservers, NSS/nsncd, resident Tailscale, routes and SSH firewall policy.
- Preserve XDG associations and udisks2 without GVFS activation. tenzyudotcom owns transcript receiver activation and timeout. Preserve archive and pairing token.
