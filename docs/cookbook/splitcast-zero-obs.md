# Splitcast Zero OBS (opt-in; physical acceptance open)

Upstream: https://github.com/tenzyu/splitcast/pull/27

Keep `local.obsCapture.enable = true` and the Phase4ms launcher. Do not enable Zero on neko5 until its Rust proxy is reproducibly packaged and the corrected SDR build has been physically tested. The working manual trial used OBS 32.1.2. Home Manager's `programs.obs-studio.package` is the single ABI authority; the Zero plugin is compiled using that exact package, not an independent unstable OBS.

After the upstream source and proxy package are available through the existing splitcast input:

```nix
local.obsCapture.zero.enable = true;
```

The option defaults off. It requires both the upstream source and a package containing `bin/zc-obs-proxy`; no fallback to a mutable local binary, no new input, no system service and no public endpoints. The missing Cargo.lock and vendor hash are upstream blockers.

Before switching, close OBS and remove the manually installed trial module using its own uninstall.sh. Do not load duplicate module IDs. The generated `osu-lazer-zero` launcher keeps the existing native Wayland/OpenGL settings, starts the proxy in one terminal and leaves arm/disarm explicit. In OBS select the Splitcast Zero source in a duplicate scene collection; preserve audio and encoder configuration. Do not initiate public streaming.

Rollback: disarm, close the game and OBS, disable only the Zero option, switch normally and use `OBS_VKCAPTURE_GL_SYNC=1 osu-lazer-capture`. No change to Phase4ms patches.
