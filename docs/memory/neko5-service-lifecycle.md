# Desktop service lifecycle: second pass

Reviewed against nixfiles develop 43cdb29 and its pinned dependencies, on
2026-12-13. This extends the [capability audit](neko5-capability-paths.md);
the normal neko5 configuration remains the deployment target. The
[Jay Book](https://mahkoh.github.io/jay/book/) was previously read in full;
revisited Running Jay, Startup Actions, Screen Sharing and the environment
and configuration sections here. The runtime source takes precedence over
the rolling book.

## GCR: the eager edge is a distribution default

Locked nixpkgs
[ff8c1669 gcr-ssh-agent.nix](https://github.com/NixOS/nixpkgs/blob/ff8c1669a92f2e940794464130164ea73ed8c9a6/nixos/modules/services/desktops/gnome/gcr-ssh-agent.nix)
defaults GCR enablement to GNOME Keyring enablement, installs gcr_4, and
adds both default.target -> gcr-ssh-agent.service and
sockets.target -> gcr-ssh-agent.socket. The actual gcr 4.4.1
[service](https://github.com/GNOME/gcr/blob/4.4.1/gcr/gcr-ssh-agent.service.in)
requires the socket; the
[socket](https://github.com/GNOME/gcr/blob/4.4.1/gcr/gcr-ssh-agent.socket.in)
owns %t/gcr/ssh and sets SSH_AUTH_SOCK in the user manager environment.
The [GCR entry point](https://github.com/GNOME/gcr/blob/4.4.1/gcr/gcr-ssh-agent.c)
preloads SSH identities and starts its service/GLib main loop. It is a
credential-aware SSH agent wrapper, not the Secret Service daemon.

Remove the eager wantedBy edge in the existing gnome-keyring feature; retain
the socket, the package, the keyring PAM/Secret Service setup, and existing
agent behavior. Do not start an additional OpenSSH agent. GCR is lazy-started,
not automatically stopped after the last request: killing it can discard
unlocked identities. The package's [Install] Also=socket means indiscriminately
disabling the service can disable the socket, too.

After the next fresh login with no agent client, expect the socket listening
and service inactive. A client may immediately start it; this is not a
failure. Test `ssh-add -l` (no identities can legitimately return nonzero)
and an existing SSH authentication workflow, verify keyring unlock and
credential consumers. If an old manual user enable symlink remains, inspect
it independently of the declarative system links. Do not kill an in-use
agent or delete keys. The previous measured GCR PSS was 4.82 MiB, not a
guaranteed saving after first use.

## GTK and Jay portals: two separate eager-start causes

GTK 1.15.3
[backend metadata](https://github.com/flatpak/xdg-desktop-portal-gtk/blob/1.15.3/data/gtk.portal.in)
advertises FileChooser, Print, Notification, Inhibit, Access, Account,
Email, DynamicLauncher and build-dependent AppChooser, Lockdown, Settings,
Wallpaper. Inhibit is intentionally disabled in the existing Jay routing.
The [service](https://github.com/flatpak/xdg-desktop-portal-gtk/blob/1.15.3/data/xdg-desktop-portal-gtk.service.in)
is Type=dbus and part of graphical-session.target, not an independently
required eager daemon. Replacing only FileChooser with Skwir or mahkoh's
GTK4 backend does not replace settings, permission dialogs or app choice.

The locked xdg-desktop-portal 1.22.1 frontend
[initialization](https://github.com/flatpak/xdg-desktop-portal/blob/1.22.1/src/xdp-context.c)
calls xdp_context_register at bus acquisition and initializes permission and document proxies, lockdown/access proxies and the configured implementations at startup, including
[Settings](https://github.com/flatpak/xdg-desktop-portal/blob/1.22.1/src/settings.c)
and
[ScreenCast](https://github.com/flatpak/xdg-desktop-portal/blob/1.22.1/src/screen-cast.c)
using synchronous GDBus proxies with G_DBUS_PROXY_FLAGS_NONE. Proxy
construction can auto-start the backend and load its properties before
a chooser or screencast session exists. A D-Bus-activatable backend is
not necessarily demand-driven at the capability level.

The pinned Jay v1.15.1 [compositor](https://github.com/mahkoh/jay/blob/v1.15.1/src/compositor.rs)
independently calls portal::run_from_compositor; the
[portal implementation](https://github.com/mahkoh/jay/blob/v1.15.1/src/portal.rs)
forks, claims its unique D-Bus name, creates io_uring/timer infrastructure,
connects to PipeWire, creates the portal object and watches displays.
The standalone CLI launches a backend and tails its log, so it is not
an ideal foreground systemd service implementation. Current book's
D-Bus activation description does not mean the pinned compositor is lazy.
The current master inspected during the book review retains the eager call.

Do not merely remove the compositor fork, kill the backend periodically, or
disable all portal interfaces: frontend startup can immediately reactivate
it. A correct further upstream change needs a foreground activation path,
non-eager proxy initialization (including capability properties/updates),
and backend session/request ownership and reconnect/shutdown contracts.
PipeWire connection establishment could be delayed until a real screencast
session only if AvailableSourceTypes/AvailableCursorModes and failure
semantics remain accurate. Preserve permission grants, cursor modes,
window/workspace/output capture and RemoteDesktop input authorization.
No experimental fork in the production host for an unproven saving.

To distinguish property discovery from actual requests, run the optional
header-only portal profile (no sudo, no D-Bus method bodies):

```sh
just portal-audit 30
```

Exercise open/save dialogs, notification activation, settings-aware clients,
and screen sharing in separate windows. The profile contains only method
headers, including bus names and object paths; review identifiers before
sharing. Match names to PID/process using busctl --user list --no-legend
while the clients are alive. GetAll/Introspect are not proof of a user-facing
operation; calls such as OpenFile, Read/ReadAll and CreateSession are
stronger evidence. Profile absence is not proof of non-use. It can fail if
bus monitoring is denied; no policy relaxation is required. Do not use the
regular dbus-monitor mode or collect credentials/payloads.

## PipeWire-Pulse: keep

The physical post-switch audit observed Firefox connected to pulse/native
(PSS 3.38 MiB for the compatibility daemon). This establishes a real
consumer. PipeWire socket activation is already enabled by nixpkgs.
Retain Pulse protocol, native PipeWire, ALSA plugins and WirePlumber.
Do not change Firefox audio backend, osu! ALSA quantum, 48 kHz clock or
hardware audio policy to optimize a few MiB. Require equivalent native
playback, capture, conferencing, device routing and latency evidence before
revisiting removal.

## Transcript receiver

Owned by tenzyudotcom, not nixfiles. Preserve existing archive path and
pairing token during reinstall. The live publisher has a 15-second heartbeat
and a 90-second lease; removing it unconditionally would change the viewer's
liveness contract. Reduce the socket-activated idle timeout to five seconds
while retaining that contract and the durable outbox. A quiet isolated
15-second heartbeat has a theoretical 1/3 idle-timeout duty fraction before
startup and other requests; do not claim this as physical performance.
A fully quiet browser with no viewer demand and instant live discovery would
need a new demand-notification mechanism; do not add a persistent broker
just to remove the receiver. Measure real duty cycle and first response.

Full hardware acceptance remains: fresh login, keyring unlock/SSH, actual
portal requests and capture, receiver systemd installation and real
before/after memory, CPU, wakeups and activation latency. No live service
or existing archive is modified from the build sandbox.
