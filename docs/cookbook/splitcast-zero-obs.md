# Splitcast Zero OBS — R10 working baseline

Upstream source: https://github.com/tenzyu/splitcast/tree/58e054deb1ff9b0d12b05e37737b8c3ac47d179a/splitcast-zero
Release CI: https://github.com/tenzyu/splitcast/actions/runs/46406719417

The R10 wire-v3 retained DMA-BUF capture replaces Phase4ms on neko5. The original
fallback source and patches are archived upstream, not installed in nixfiles.
The Splitcast product input and remote production configuration are unchanged.

This consumer pins the exact Zero source commit using fetchGit until the
release NAR identity is available. There is no mutable fallback and no new
system service. Upstream owns packaging and the launcher; Home Manager's
actual OBS package remains the plugin ABI authority.

```nix
programs.splitcast-zero.enable = true;
```

Before activating: verify the release CI and nixfiles evaluation/build, close
osu! and OBS, and uninstall the old manually installed Zero plugin with its
own uninstall.sh. Duplicate OBS module IDs must not coexist. Use the same
OBS scene settings and one Splitcast Zero source. Start `osu-lazer-zero`
in a terminal, start the replay, then press Enter to arm; start recording
only after the first valid frame.

Shutdown: stop recording, press Enter to disarm, close OBS to drain the
retained pin, then close osu!. R10 may fail closed if the producer destroys
a still-pinned buffer. This is a known lifecycle defect, not a reason to
relax the ownership invariant.

Rollback if package, ABI, or gameplay regresses: explicitly boot/select the
previous working NixOS generation. Do not enable a second capture pipeline.
No automatic fallback or public broadcast is configured.
