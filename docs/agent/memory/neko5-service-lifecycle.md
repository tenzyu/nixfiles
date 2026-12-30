# Desktop service lifecycle

Check [locked inputs](../../../flake.lock) and [measure the active session](neko5-capability-paths.md#reproducible-evidence).

## Why GCR starts at login

[nixpkgs](https://github.com/NixOS/nixpkgs/blob/ff8c1669a92f2e940794464130164ea73ed8c9a6/nixos/modules/services/desktops/gnome/gcr-ssh-agent.nix) ties GCR to Keyring and starts both service and socket. The socket exports SSH_AUTH_SOCK. Secret Service is independent.

The [gnome-keyring feature](../../../modules/features/desktop/gnome-keyring.nix) drops only eager wantedBy startup. Keep socket activation, package, PAM and Secret Service. Never add another OpenSSH agent. Disabling the service can disable its socket through [Install] Also=socket. GCR stays active after use because stopping it can lose unlocked identities.

At fresh login expect a listening socket and inactive service unless a client already triggered it. Test `ssh-add -l` (nonzero is valid without identities), existing SSH authentication, keyring unlock and credential consumers. Check stale manual user enable symlinks separately from system links. Never kill an active agent or delete keys. Initial inactivity cannot predict memory after use.

## GTK and Jay portals: two separate eager-start causes

[GTK](https://github.com/flatpak/xdg-desktop-portal-gtk/blob/1.15.3/data/gtk.portal.in) also handles settings, permissions and app choice. A file chooser alone cannot replace it.

[Frontend initialization](https://github.com/flatpak/xdg-desktop-portal/blob/1.22.1/src/xdp-context.c) can start Settings and ScreenCast backends through synchronous GDBus proxies before user requests. Independently, [Jay](https://github.com/mahkoh/jay/blob/v1.15.1/src/compositor.rs) forks its [portal](https://github.com/mahkoh/jay/blob/v1.15.1/src/portal.rs) and connects to PipeWire. Jay's CLI tails logs, so systemd cannot supervise the portal directly through that command.

Frontend startup can reactivate the backend. Never rely on removing the fork, periodic kills or disabling all interfaces. Keep experimental forks off production. Upstream needs foreground activation, lazy proxies with property updates, session/request ownership and reconnect/shutdown rules. Defer PipeWire until capture only if AvailableSourceTypes/AvailableCursorModes and failures stay accurate. Preserve grants, cursor modes, window/workspace/output capture and RemoteDesktop input authorization.

Optionally profile headers without sudo or method bodies.

```sh
just portal-audit 30
```

Test open/save, notification activation, settings clients and sharing in separate windows. Review bus names and object paths before sharing. Match live clients to PIDs with busctl --user list --no-legend. GetAll/Introspect show discovery. OpenFile, Read/ReadAll and CreateSession better indicate use. Missing calls cannot rule out use. If monitoring fails, keep policy intact. Never use regular dbus-monitor or collect credentials or payloads.

## Keep PipeWire-Pulse

Reviewers observed Firefox using Pulse in [PR #190](https://github.com/tenzyu/nixfiles/pull/190). Keep nixpkgs socket activation, Pulse, native PipeWire, ALSA plugins and WirePlumber. Preserve Firefox's backend, osu! ALSA quantum, clock and hardware policy. Require equivalent native playback, capture, conferencing, routing and latency evidence before removal.

## Transcript receiver

The [transcript receiver and viewer](https://github.com/tenzyu/tenzyudotcom) project owns socket activation, publisher heartbeats, viewer leases and idle timeout through its installer and protocol. Keep policy there. Preserve archive path and pairing token. Measure duty cycle and first response before claiming memory savings.

Hardware acceptance still requires fresh login, keyring unlock/SSH, portal requests and capture, receiver systemd installation and before/after memory, CPU, wakeups and activation latency. Sandbox builds leave live services and archives untouched.
