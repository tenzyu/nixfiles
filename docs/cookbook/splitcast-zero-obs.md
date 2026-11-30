# Splitcast Zero — stable R10 capture

The independent `splitcast-zero` flake input tracks
[splitcast-zero-stable](https://github.com/tenzyu/splitcast/tree/splitcast-zero-stable).
It is pinned by flake.lock to an exact source revision and NAR hash.
The upstream stable branch advances only to verified, published releases
(not arbitrary development commits). The Splitcast product input is independent.

Update normally with `nix flake update`, or update only capture with
`nix flake update splitcast-zero`. No version edits are necessary.
Review the lock diff and build the neko5 generation before activation.

neko5 imports the upstream overlay and selects the ordinary packages:

```nix
programs.obs-studio.plugins = [
  (pkgs.obs-studio-plugins.splitcast-zero.override {
    obs-studio = config.programs.obs-studio.package;
  })
];
home.packages = [pkgs.osu-lazer-capture];
```

There is no custom enable option, Phase4ms plugin, or alternate fallback.
For the initial migration only, close OBS and osu! and remove the old manually
installed plugin with its own uninstall.sh before switching.
Do not load duplicate module IDs.

Choose **osu! lazer (Capture)** in the app launcher. No terminal, no Enter.
Capture is authorized until osu! exits; focus or fullscreen changes do not
disarm it. Source loss pauses the selected source and automatically recovers
when a unique compatible source returns. Unsupported DMA-BUF layouts can
temporarily repeat a held frame or show no image. Keep the same OBS scene
settings; start recording after the first valid image. Normal osu! is unchanged.
`osu-lazer-capture --stop` explicitly revokes authorization;
`--diagnostic` retains manual arm for debugging. Unsafe protocol or ownership
faults remain fail-closed.

The R10 retained BO ownership, real GPU fence completion and two-pin cap remain
in force. Physical gameplay/scanout/startup/teardown regression testing remains
necessary for each material lifecycle change. No public stream or automatic
recording is configured. On regression, select the previous working NixOS
generation or restore the previous flake.lock.

Upstream release promotion policy: verify release CI, confirm a non-draft,
non-prerelease GitHub release and its immutable tag target, then fast-forward
splitcast-zero-stable to that exact commit. Never force-update the stable ref
or point it at an unverified candidate.
