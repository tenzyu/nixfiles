# Splitcast Zero 0.1.1 — packaged R10 capture

Release: https://github.com/tenzyu/splitcast/releases/tag/splitcast-zero-v0.1.1
Release CI: https://github.com/tenzyu/splitcast/actions/runs/46409432443

neko5 imports the upstream Zero overlay through the separate, locked `splitcast-zero` source input. The Splitcast product input remains unchanged.
The host selects the ordinary OBS plugin and launcher packages:
```nix
programs.obs-studio.plugins = [
  (pkgs.obs-studio-plugins.splitcast-zero.override {
    obs-studio = config.programs.obs-studio.package;
  })
];
home.packages = [pkgs.osu-lazer-capture];
```

There is no custom enable option, Phase4ms plugin, or alternate fallback.
The old manually installed plugin must be removed with its own uninstall.sh
after closing OBS and osu! and before switching. Do not load duplicate module IDs.

Choose **osu! lazer (Capture)** in the app launcher. No terminal, no Enter.
The launcher authorizes capture automatically; admission requires confirmed
fullscreen osu! and an eligible original DMA-BUF. Keep the same OBS scene
settings; start recording after the first valid image. Normal osu! remains unchanged.
`osu-lazer-capture --stop` disarms; `--diagnostic` enables manual arm for debugging.
Source loss or fullscreen exit disarms permanently; restart the capture launcher.

v0.1.1 distinguishes protocol destruction and allocation lifetime. It keeps
the pinned storage until actual GPU completion, without a synthetic release.
Physical startup, close, gameplay and scanout regression tests remain required.
No public stream or automatic recording is configured. On regression, select
the previous working NixOS generation; no second installed capture pipeline.
