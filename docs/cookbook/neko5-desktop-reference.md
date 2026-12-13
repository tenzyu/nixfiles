# neko5 desktop configuration reference

## Source ownership and fixed settings

- Host choices and eDP-1 mode: [configuration](../../modules/00-hosts/neko5/configuration.nix);
  [opt-in Gamescope output](../../modules/00-hosts/neko5/specialisations.nix);
  [physical performance policy](../../modules/00-hosts/neko5/performance.nix).
- Standalone iwd owns Wi-Fi association and IP configuration; dhcpcd owns
  Ethernet. iwmenu/Rofi is transient; preserve DNS, no-power-save policy and
  Tailscale/SSH. GVFS is disabled; MIME, menus and udisks2 remain.
- Jay owns session, portal, native workspace actions and screenshots.
  Selected Alacritty, Rofi, cclip, Fcitx5 and Herdr integrations compose its
  TOML or scoped package settings; no implicit alternate launcher or cliphist fallback.
- [PipeWire host policy](../../modules/60-integrations/audio/neko5-pipewire.nix):
  48 kHz, ALC257 analog sink periods 128 × 3, headroom 0, suspend timeout 5 s;
  direct RTKit for PipeWire-Pulse. Keep RTKit limits and thermal protection.
- [osu! client integration](../../modules/60-integrations/audio/neko5-pipewire-osu-lazer.nix):
  XDG drop-in visible in the AppImage FHS namespace; match
  `alsa_playback.osu!` and cap graph negotiation at `64/48000`. Keep
  native `node.latency = 441/44100`. Q64 expected, smaller possible.
  Shared playback clients share quantum; independent USB capture is not
  forced. The XDG RTKit drop-in is client-context-wide, not stream-specific.
  No global quantum override or manual RT promotion.
- Native 1366×768 (~60 Hz), scale 1, Jay direct scanout requested,
  tearing `variant2` on eDP-1 only (generic default `variant3`), VRR never,
  XWayland disabled. Keep official osu! fullscreen, OpenGL, embedded OTD,
  `Limit8x` (~480 Draw Hz). The normal neko5 osu! launcher exports
  `INTEL_DEBUG=noccs` only to its process tree; the Gamescope probe and other
  hosts retain defaults. Nix does not overwrite mutable in-game settings.
  Keep the default 1.5 ms flip margin and i915 FBC/PSR/DC/DDB policies.
  See [dated presentation evidence](https://github.com/tenzyu/nixfiles/blob/050bd373eaa20e65134b33d79888d77c784a9371/docs/research/neko5-presentation-log.md).
- The physical performance policy enables HuC authentication only
  (`i915.enable_guc=2`) on neko5. GuC submission stays disabled; applications
  still choose their own VA-API entrypoint. This is intended to enable
  VDEnc CBR/VBR on Comet Lake, not to change osu! presentation or force
  OBS Low Power Encoding. Verify firmware authentication after reboot.
- Zex is the default directory handler; Skwir remains independently available.
  osu! lazer owns .osz/.osk via standard XDG MIME registration, independent of
  file managers. Ark remains available for ordinary archives. GTK FileChooser
  portal unchanged. cclip 3.3.1 builds pinned C/Meson source (no official binary
  found). Alacritty, dua-cli and GitUI replace Kitty, ncdu and Lazygit.
  Restore stock Rofi 2.0 (native Wayland) after the operator observed slow
  or missing Tofi launches; cclip/Herdr capture remains unchanged. QDirStat and dust remain available.

## Interactive resource policy

- Keep dynamic Intel HWP P-states with performance EPP, thermald, and the
  existing presentation/audio policy. Do not add forced GPU clocks, permanent
  CPU latency QoS, or a separate resource governor without evidence.
- Keep LZ4 zram at 50% logical capacity, priority 100, and swap readahead
  disabled. Use kernel-default swappiness (60) and VFS cache pressure (100)
  on neko5; these are reclaim policy choices, not measured frame-time gains.
- Store deduplication runs through the native low-priority scheduled optimiser
  instead of on every store import. Neither the optimiser nor GC catches up
  missed calendar runs on boot. See [store maintenance](nix-store-clean.md).
- Set `nix.settings.max-jobs = 0` on neko5 to send ordinary builds to
  the existing neko7 remote builder instead of running them locally. Nix
  still evaluates locally, substitutes/imports store paths, and may build
  derivations marked `preferLocalBuild` locally. An uncached build requiring
  an unavailable remote builder can fail. For explicit recovery, an operator
  can override the limit per Nix invocation with `--max-jobs 1`; no automatic
  local fallback is configured.
  See [Nix max-jobs](https://nix.dev/manual/nix/2.34/command-ref/conf-file#conf-max-jobs).
- The shared [Firefox feature](../../modules/50-features/desktop/firefox.nix)
  leaves graphics capability detection and process priority to upstream
  defaults, omitting force-enable preferences and the unverified old VA-API
  preference. Low-memory tab unloading remains enabled. No host override,
  preference reset or compatibility migration is added; existing profile
  values are not rewritten by this removal. Firefox 161.0 already trims
  transient WebRender resources when a renderer pauses
  (mode 2 by default). Jay 1.15.1 and GTK 3.24.52 support forwarding hidden
  toplevel state to Firefox's occlusion handling. Forced-active windows and
  Document Picture-in-Picture can keep a compositor active. This is a source
  finding, not a measurement of memory saved or hardware acceleration status.
  See [Firefox visibility policy](https://github.com/mozilla-firefox/firefox/blob/FIREFOX_161_0_RELEASE/docshell/base/CanonicalBrowsingContext.cpp#L2077-L2103)
  and [renderer trimming](https://github.com/mozilla-firefox/firefox/blob/FIREFOX_161_0_RELEASE/gfx/webrender_bindings/RendererOGL.cpp#L382-L399).

See the [desktop operation and measurement procedure](neko5-desktop.md).
