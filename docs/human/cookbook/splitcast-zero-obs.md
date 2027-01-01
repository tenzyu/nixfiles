# Splitcast Zero — stable R10 capture

[Capture branch](https://github.com/tenzyu/splitcast/tree/splitcast-zero-stable) · [Locked inputs](../../../flake.lock) · [Separate product update](../../agent/playbooks/splitcast-consumer.md)

Update with `just lock update`, or update only capture with
`just lock update splitcast-zero`. No version edits are necessary.
Review the lock diff and build the neko5 generation before activation.

Use the [packaged plugin and launcher](../../../modules/features/splitcast/splitcast-zero-obs.nix). Avoid manually loading the same module ID.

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
