# Desktop service lifecycle

Check [locked inputs](../../../flake.lock) and [measure the active session](neko5-capability-paths.md#reproducible-evidence).

## GCR: the eager edge is a distribution default

In [ff8c1669 gcr-ssh-agent.nix](https://github.com/NixOS/nixpkgs/blob/ff8c1669a92f2e940794464130164ea73ed8c9a6/nixos/modules/services/desktops/gnome/gcr-ssh-agent.nix), GCR defaults to GNOME Keyring's enablement. nixpkgs installs gcr_4 and enables gcr-ssh-agent.service under default.target and gcr-ssh-agent.socket under sockets.target. The GCR 4.4.1 [service](https://github.com/GNOME/gcr/blob/4.4.1/gcr/gcr-ssh-agent.service.in) requires the [socket](https://github.com/GNOME/gcr/blob/4.4.1/gcr/gcr-ssh-agent.socket.in), which owns %t/gcr/ssh and sets SSH_AUTH_SOCK in the user manager. The [GCR entry point](https://github.com/GNOME/gcr/blob/4.4.1/gcr/gcr-ssh-agent.c) preloads SSH identities and starts a GLib loop. Secret Service runs separately.

The [gnome-keyring feature](../../../modules/features/desktop/gnome-keyring.nix) drops only eager wantedBy startup. Keep socket activation, package, PAM and Secret Service. Never add another OpenSSH agent. Disabling the service can disable its socket through [Install] Also=socket. GCR stays active after use because stopping it can lose unlocked identities.

At fresh login expect a listening socket and inactive service unless a client already triggered it. Test `ssh-add -l` (nonzero is valid without identities), existing SSH authentication, keyring unlock and credential consumers. Check stale manual user enable symlinks separately from system links. Never kill an active agent or delete keys. Initial inactivity cannot predict memory after use.

## GTK and Jay portals: two separate eager-start causes

GTK 1.15.3 [backend metadata](https://github.com/flatpak/xdg-desktop-portal-gtk/blob/1.15.3/data/gtk.portal.in) lists FileChooser, Print, Notification, Inhibit (disabled for Jay), Access, Account, Email, DynamicLauncher and build-dependent AppChooser, Lockdown, Settings and Wallpaper. Its Type=dbus [service](https://github.com/flatpak/xdg-desktop-portal-gtk/blob/1.15.3/data/xdg-desktop-portal-gtk.service.in) belongs to graphical-session.target without requiring eager startup. Skwir or mahkoh's GTK4 chooser cannot replace settings, permission dialogs or app choice.

At bus acquisition, xdg-desktop-portal 1.22.1 [initialization](https://github.com/flatpak/xdg-desktop-portal/blob/1.22.1/src/xdp-context.c) calls xdp_context_register for permission, document, lockdown, access and configured proxies. Synchronous GDBus proxies for [Settings](https://github.com/flatpak/xdg-desktop-portal/blob/1.22.1/src/settings.c) and [ScreenCast](https://github.com/flatpak/xdg-desktop-portal/blob/1.22.1/src/screen-cast.c) use G_DBUS_PROXY_FLAGS_NONE. They can start backends and fetch properties before any chooser or capture request.

Jay v1.15.1's [compositor](https://github.com/mahkoh/jay/blob/v1.15.1/src/compositor.rs) calls portal::run_from_compositor independently. Reviewed master did too, despite the book describing D-Bus activation. The [portal implementation](https://github.com/mahkoh/jay/blob/v1.15.1/src/portal.rs) forks, claims its bus name, initializes io_uring and timers, connects to PipeWire, creates the portal and watches displays. The CLI launches a backend and tails logs, complicating foreground systemd use.

Frontend startup can reactivate the backend. Never rely on removing the fork, periodic kills or disabling all interfaces. Keep experimental forks off production. Upstream needs foreground activation, lazy proxies with property updates, session/request ownership and reconnect/shutdown rules. Defer PipeWire until capture only if AvailableSourceTypes/AvailableCursorModes and failures stay accurate. Preserve grants, cursor modes, window/workspace/output capture and RemoteDesktop input authorization.

Optionally profile headers without sudo or method bodies.

```sh
just portal-audit 30
```

Test open/save, notification activation, settings clients and sharing in separate windows. Review bus names and object paths before sharing. Match live clients to PIDs with busctl --user list --no-legend. GetAll/Introspect show discovery. OpenFile, Read/ReadAll and CreateSession better indicate use. Missing calls cannot rule out use. If monitoring fails, keep policy intact. Never use regular dbus-monitor or collect credentials or payloads.

## PipeWire-Pulse: keep

Reviewers observed Firefox using Pulse in [PR #190](https://github.com/tenzyu/nixfiles/pull/190). Keep nixpkgs socket activation, Pulse, native PipeWire, ALSA plugins and WirePlumber. Preserve Firefox's backend, osu! ALSA quantum, clock and hardware policy. Require equivalent native playback, capture, conferencing, routing and latency evidence before removal.

## Transcript receiver

The [transcript receiver and viewer](https://github.com/tenzyu/tenzyudotcom) project owns socket activation, publisher heartbeats, viewer leases and idle timeout through its installer and protocol. Keep policy there. Preserve archive path and pairing token. Measure duty cycle and first response before claiming memory savings.

Hardware acceptance still requires fresh login, keyring unlock/SSH, portal requests and capture, receiver systemd installation and before/after memory, CPU, wakeups and activation latency. Sandbox builds leave live services and archives untouched.
