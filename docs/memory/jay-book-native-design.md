# Jay native control-plane design

Read [The Jay Book](https://mahkoh.github.io/jay/book/) and the source version selected by [flake.lock](../../flake.lock). The pinned runtime schema, not the rolling book, defines supported TOML. See [Jay feature](../../modules/features/desktop/jay/default.nix).

## Compatibility

Use the [capability audit](neko5-capability-paths.md) to identify clients and protocols before removing a bridge. Verify capture, clipboard ownership, input, audio and osu! presentation on the hardware. Compare matched measurements of memory, wakeups and latency. A smaller closure alone provides no performance evidence.

## Native runtime and configuration boundary

The [pinned v1.15.1 implementation](https://github.com/mahkoh/jay/tree/e0a14f3b49002ee94d77d0dd7994d927a21d7798) is authoritative:
[configuration loader](https://github.com/mahkoh/jay/blob/e0a14f3b49002ee94d77d0dd7994d927a21d7798/src/config.rs),
[TOML runtime](https://github.com/mahkoh/jay/blob/e0a14f3b49002ee94d77d0dd7994d927a21d7798/toml-config/src/lib.rs),
[shortcut modes](https://github.com/mahkoh/jay/blob/e0a14f3b49002ee94d77d0dd7994d927a21d7798/toml-config/src/shortcuts.rs),
[generated schema](https://github.com/mahkoh/jay/blob/e0a14f3b49002ee94d77d0dd7994d927a21d7798/toml-spec/spec/spec.generated.json).
The [author's programmable configuration](https://github.com/mahkoh/my-jay-config/tree/53f8b49c1bcccdd4f3955a7266f495874e64d268) demonstrates the design pattern: one device handler for initial enumeration and hotplug; connector events drive arrangement; one configuration-owned timer samples CPU/memory; graphics and idle hooks own launches. Its device-specific mappings and status format are not neko5 policy.

| Responsibility | Implementation and lifecycle |
| --- | --- |
| Seat and shortcuts | TOML compiled to native bindings. One generated mode map defines its actions and help. The native latch is cancelled before the next bound action; every inherited and mode-specific binding restores the normal bar color before its action. Reload resets mode bindings/theme. |
| Input / output | Native match rules and connector/input events in the pinned TOML runtime. Device filter new applies rules at first discovery and preserves runtime adjustments across reload; use all only when intentionally reapplying the declared device policy. The runtime removes disconnected connectors/input devices from its tracked sets. |
| Graphics / idle | on-graphics-initialized registers startup actions once per compositor session; no periodic check. Idle hook and explicit PAM-backed locker own screen locking; no automatic lock policy until accepted. |
| Bar | Jay draws the existing native bar and workspace tabs. No status program is selected, so no status sampling daemon or periodic helper is needed. The current mode projects its state to the native theme; a transient Mako notification provides readable help. Do not add a second clock, tray, CPU or memory sampler without an actual requirement. |
| Workspace cycle | Named actions avoid subprocesses but retain a keyboard-selected cursor. The pinned show-workspace action takes a literal name. Pointer/bar switches do not update that cursor; numeric workspace keys resynchronize it. The Rust seat API can read the current workspace, but replacing the TOML runtime solely for this behavior is disproportionate. |
| Monitoring | Audit commands are explicit, finite observations. No persistent poller is introduced. |

### Rust configuration admission

The official jay-config API exposes set_status, named timers, async tasks and seat/input/connector callbacks. Timer lifetimes are bound to a loaded configuration: reloading the library destroys its timers. Async tasks are cooperative work on the configuration runtime, not permission to block or spawn unconstrained threads. A status sampler would need bounded nonblocking acquisition and measured callback cost. The existing TOML status field instead starts a program with pipes; it is not a static text setter.

Jay tries config.so first, using the JAY_CONFIG_ENTRY_V1 entry and an inode-aware dlopen path; the built-in TOML implementation is selected if the custom library cannot load. A custom library replaces the configuration entry point rather than being an additive TOML hook. The upstream TOML crate exports configure but also owns reload, bindings, triggers and unload cleanup. Do not override its callbacks independently or rely on an undocumented composition ABI. A future Rust configuration must use the exact packaged Jay source revision, be built reproducibly, handle both configuration reload kinds and failure fallback explicitly, and pass event-loop, lifecycle and recovery checks. No config.so is installed by the current configuration.

## Ownership and guardrails

- Jay: compositor, window/input/output state, action execution, graphical
  session ownership, screen capture and native portal backend.
- NixOS/Home Manager: lifecycle policy, permissions/PAM, declarative settings,
  package dependencies and generation rollback.
- Existing transient clients: Rofi launcher, still/slurp/grim area selection,
  wl-copy clipboard owner. Native full capture does not imply native interactive
  frozen selection. Keep legacy capture until side-by-side physical comparison.
- Fcitx5/Mozc and cclip: genuine independent responsibilities; retain the
  previously verified privileged startup. Keep the existing privilege boundary until native input compatibility is established.
- Tailscale remains resident. I/O pressure attributed to the known Jay behavior
  is reported but not a performance gate for this project.
- Portal reality:
  [v1.15.1 compositor source](https://github.com/mahkoh/jay/blob/e0a14f3b49002ee94d77d0dd7994d927a21d7798/src/compositor.rs)
  calls `portal::run_from_compositor`. A D-Bus service file
  alone does not prove that the backend is demand-started. Do not remove it,
  the GTK fallback or dconf without independent capture/file-picker tests.
- Native screenshot uses
  [Jay's CLI implementation](https://github.com/mahkoh/jay/tree/e0a14f3b49002ee94d77d0dd7994d927a21d7798/src/cli)
  with the packaged compositor. Preserve the clipboard on capture failure.
  Output, cursor, color and performance parity remain physical checks.
- Locker capabilities are confined to the launch tag; the tag is a
  routing/capability mechanism, not an authentication boundary. PAM is
  independent. Do not enable auto-lock until successful lock/unlock and recovery.
- No new always-running application, daemon, status poller, D-Bus monitor,
  or screenshot worker is introduced by the native controls. No idle RAM
  savings are claimed before measurement.

The implementation and physical test procedure are in
[neko5 desktop](../cookbook/neko5-desktop.md).
