# Jay Book: native control-plane design

Reviewed on 2026-12-13 for neko5. This is a maintained decision record, not a
copy of upstream documentation. Read [The Jay Book](https://mahkoh.github.io/jay/book/)
and its [complete print view](https://mahkoh.github.io/jay/book/print.html)
before extending this design. The complete rendered main text was read in
chapter order (34 chapters, 247,974 characters). Retrieved print HTML SHA-256:
`c255b56386897db60a4ea45d099cf38ede01377f5e325e62bbb5607c126c6193`.
Book source inspected at
[26cca107](https://github.com/mahkoh/jay/tree/26cca1079b73e7a626d2428d83624eef6a00bb6d/book).
The runtime compatibility boundary is the nixfiles lock, currently
[Jay v1.15.1 / e0a14f3](https://github.com/mahkoh/jay/tree/e0a14f3b49002ee94d77d0dd7994d927a21d7798),
not the moving book. The packaged source's generated TOML schema is used
for validation. A valid schema is not a physical acceptance test.

## Chapter coverage and consequence

The following inventory follows the book's table of contents. It records
what each chapter contributes to the design and which decisions are deferred.
Links point to the pinned book source where available; use the hosted book
for navigation and check the running release before applying examples.

| Chapter | Consequence for nixfiles |
| --- | --- |
| Introduction | Jay owns compositor state; avoid another desktop/session controller. |
| Features | Prefer native protocols/actions when they satisfy the actual requirement, not merely because they exist. |
| Installation | Use the pinned Nix package; do not install a second compositor from an ad hoc upstream build. |
| Running Jay | Preserve the local VT, logind, graphical-session target and separate Gamescope trial. Current book backend options differ from v1.15.1 (which has x11, metal, headless). |
| Control Center | Native interactive inspection instead of another display/input settings GUI; do not treat runtime modifications as persistent declarative configuration. |
| Configuration Overview | Model actions, matches and output settings as Nix values, generate TOML once, and check against the runtime release's schema. |
| Keymaps & Repeat Rate | Preserve proven XKB/IME behavior; no speculative repeat-rate or input latency changes. |
| Shortcuts | Native named actions, compositions and fixed key ownership; preserve numbered-workspace and application-scope contracts. |
| Startup Actions | on-graphics-initialized runs once, not on every reload. Keep D-Bus environment import and existing cclip/Fcitx startup order. |
| Environment Variables | Distinguish child-process env from compositor env; retain startup launcher variables and systemd activation import. |
| Outputs | Preserve physical eDP mode and tearing override; a separately named virtual output is a trial, created by explicit action only. |
| Input Devices | Inspect actual device attributes with read-only CLI. Do not invent match criteria for tablet, mouse or keyboard. |
| GPUs | Inspect device/renderer before changing policy; preserve working Intel CCS, Vulkan/renderer and scanout behavior. |
| Idle & Screen Locking | Jay's idle action can invoke a locker without a separate idle daemon. Manual tagged swaylock first; auto idle timeout opt-in only after physical PAM acceptance. |
| Theme & Appearance | Keep existing theme; optional native bar/title visibility actions rather than new appearance daemons. |
| Status Bar | The built-in bar is sufficient for current workspace state. No speculative polling or extra status process. |
| Xwayland | Keep disabled; do not enable a compatibility server as a workaround. Gamescope retains its independent requirement. |
| Transactions | Layout transaction/state coordination belongs to Jay; preserve current behavior, no timing changes. |
| Miscellaneous | Keep explicit startup/reload and device-config-filter policy; avoid exposing unauthenticated libei socket or deleting logs by default. |
| Tiling | Add native mono/focus-parent actions, leave existing split/focus keys unchanged. |
| Workspaces | Retain current numeric cycle; do not claim mouse/bar transitions update its named-action state. |
| Overlays | Trial scratch overlay and hide-overlays action; no eagerly launched scratch application. |
| Floating Windows | Existing toggle-float remains; no blanket floating rules or forced placement. |
| Mouse Interactions | Do not change pointer/drag bindings, particularly while gaming. |
| Input Modes | One-shot latch-mode provides a native secondary command namespace without a keybind daemon. |
| Window & Client Rules | Prefer scoped tags and only required capabilities for new tools. Never weaken existing IME to an unverified tagged path. |
| Counters & Triggers | Native first/last-match transitions can replace event polling when ownership is proven. Counters reset and existing matches are reapplied on reload; do not use them as authoritative system service leases. |
| Screen Sharing | Keep Jay ScreenCast/RemoteDesktop and PipeWire. Explicit virtual output is not a substitute for portal negotiation or Splitcast capture validation. |
| HDR & Color Management | Observe first; no HDR/transfer/bit-depth override of the working display. |
| Environment Variables Read by Jay | jay.env is compositor configuration and real environment wins; keep startup env stable. |
| Tracing Wayland Messages | On-demand debugging only; traces can contain typed input and clipboard data, never collect by default. |
| CLI | Native JSONL inspection (version, pid, randr, input, idle, xwayland, color-management); capture via native screenshot in isolated trial. |
| Troubleshooting | Prefer logs, targeted read-only queries, known-good generation and local VT recovery. |
| Debugfs Development | Useful unstable internal diagnostics; do not mount or persist FUSE or treat its layout as a public stable API. |

## Ownership and guardrails

- Jay: compositor, window/input/output state, action execution, graphical
  session ownership, screen capture and native portal backend.
- NixOS/Home Manager: lifecycle policy, permissions/PAM, declarative settings,
  package dependencies and generation rollback.
- Existing transient clients: Rofi launcher, still/slurp/grim area selection,
  wl-copy clipboard owner. Native full capture does not imply native interactive
  frozen selection. Keep legacy capture until side-by-side physical comparison.
- Fcitx5/Mozc and cclip: genuine independent responsibilities; retain the
  previously verified privileged startup. A prior ordinary tagged IME socket
  failed Japanese input. Do not reintroduce it as a cleanup.
- Tailscale remains resident. I/O pressure attributed to the known Jay behavior
  is reported but not a performance gate for this project.
- Portal reality: both
  [v1.15.1 compositor source](https://github.com/mahkoh/jay/blob/e0a14f3b49002ee94d77d0dd7994d927a21d7798/src/compositor.rs)
  and inspected master call `portal::run_from_compositor`. A D-Bus service file
  alone does not prove that the backend is demand-started. Do not remove it,
  the GTK fallback or dconf without independent capture/file-picker tests.
- Native screenshot uses
  [Jay's CLI implementation](https://github.com/mahkoh/jay/tree/e0a14f3b49002ee94d77d0dd7994d927a21d7798/src/cli)
  with the packaged compositor. Preserve the clipboard on capture failure.
  Output, cursor, color and performance parity remain physical checks.
- New locker capabilities are confined to the launch tag; the tag is a
  routing/capability mechanism, not an authentication boundary. PAM is
  independent. Do not enable auto-lock until successful lock/unlock and recovery.
- No new always-running application, daemon, status poller, D-Bus monitor,
  or screenshot worker is introduced in the native candidate. No idle RAM
  savings are claimed before measurement.

The implementation and physical test procedure are in
[neko5 desktop](../cookbook/neko5-desktop.md).
