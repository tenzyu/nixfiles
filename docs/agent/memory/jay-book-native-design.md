# Jay native control-plane design

Read [The Jay Book](https://mahkoh.github.io/jay/book/) alongside [flake.lock](../../../flake.lock). The pinned runtime schema defines supported TOML for the [Jay feature](../../../modules/features/desktop/jay/default.nix).

## Compatibility

Before removing a bridge, identify clients and protocols in the [capability audit](neko5-capability-paths.md). Test capture, clipboard ownership, input, audio and osu! presentation on hardware. Compare matched memory, wakeups and latency. Closure size cannot prove performance.

## Native runtime and configuration boundary

Check the [pinned v1.15.1 implementation](https://github.com/mahkoh/jay/tree/e0a14f3b49002ee94d77d0dd7994d927a21d7798) through its [configuration loader](https://github.com/mahkoh/jay/blob/e0a14f3b49002ee94d77d0dd7994d927a21d7798/src/config.rs), [TOML runtime](https://github.com/mahkoh/jay/blob/e0a14f3b49002ee94d77d0dd7994d927a21d7798/toml-config/src/lib.rs), [shortcut modes](https://github.com/mahkoh/jay/blob/e0a14f3b49002ee94d77d0dd7994d927a21d7798/toml-config/src/shortcuts.rs) and [generated schema](https://github.com/mahkoh/jay/blob/e0a14f3b49002ee94d77d0dd7994d927a21d7798/toml-spec/spec/spec.generated.json).

The [author's programmable configuration](https://github.com/mahkoh/my-jay-config/tree/53f8b49c1bcccdd4f3955a7266f495874e64d268) handles discovery and hotplug together, arranges connectors on events, samples CPU/memory with one timer and launches through graphics and idle hooks. Its mappings and status format are device-specific.

| Responsibility | Implementation and lifecycle |
| --- | --- |
| Seat and shortcuts | One TOML mode map generates native actions and help. Before the next bound action Jay cancels the latch. All bindings, including inherited ones, restore normal bar color before acting. Reload resets bindings and theme. |
| Input and output | Device filter `new` applies on discovery, preserving edits across reload. Use `all` only for deliberate reapplication. The runtime forgets disconnected devices and connectors. |
| Graphics and idle | on-graphics-initialized registers startup once per session. Idle hooks and explicit PAM locking require no poller. |
| Bar | Native tabs and theme show workspaces and mode. Mako shows transient help. No status program runs. Add clocks, trays or CPU/memory sampling only when required. |
| Workspace cycle | Named actions avoid subprocesses. Because show-workspace needs a literal name, pointer/bar changes leave the keyboard cursor stale. Numeric keys resynchronize it. Reading the workspace via Rust's seat API alone cannot justify replacing TOML. |
| Monitoring | Run finite audits on demand. |

### Rust configuration admission

jay-config exposes set_status, named timers, cooperative async tasks and seat/input/connector callbacks. Reload destroys configuration timers. Avoid blocking and unbounded threads. Status sampling requires bounded nonblocking reads and measured callback cost. TOML status launches a piped program instead of setting text.

Jay first tries config.so via inode-aware dlopen and JAY_CONFIG_ENTRY_V1. Load failure selects built-in TOML. A custom library replaces the entry point. Although the TOML crate exports configure, it owns reload, bindings, triggers and unload cleanup. Never override individual callbacks or assume an undocumented composition ABI.

No config.so is installed. Require reproducible builds against the exact packaged Jay revision, explicit handling of both reload kinds and failure fallback, and event-loop, lifecycle and recovery checks.

## Ownership and guardrails

- Jay owns composition, windows, input/output, actions, graphical session, capture and native portal backend.
- NixOS and Home Manager own lifecycle policy, permissions/PAM, settings, dependencies and generation rollback.
- Keep Rofi, still/slurp/grim and wl-copy. Full capture cannot establish frozen selection parity. Compare both on hardware before retiring legacy capture.
- Keep Fcitx5/Mozc and cclip separate. Preserve verified privileged startup until native input compatibility is proven.
- Keep Tailscale resident. Report known Jay I/O pressure without using it as a performance gate.
- [v1.15.1 compositor source](https://github.com/mahkoh/jay/blob/e0a14f3b49002ee94d77d0dd7994d927a21d7798/src/compositor.rs) calls `portal::run_from_compositor`. D-Bus files cannot prove lazy startup. Keep the backend, GTK fallback and dconf pending independent capture and picker tests.
- Pair [Jay's CLI implementation](https://github.com/mahkoh/jay/tree/e0a14f3b49002ee94d77d0dd7994d927a21d7798/src/cli) with the packaged compositor. Preserve clipboard contents on failure. Test output, cursor, color and performance parity on hardware.
- Restrict locker capabilities to the launch tag. PAM handles authentication separately. Require successful lock/unlock, recovery and acceptance before auto-lock.
- Native controls add no resident app, daemon, status poller, D-Bus monitor or screenshot worker. Measure idle RAM before claiming savings.

See [neko5 desktop](../../human/cookbook/neko5-desktop.md) for implementation and physical tests.
