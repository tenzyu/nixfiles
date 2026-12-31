# Check neko5 desktop changes

See [invariants](../memory/neko5-desktop-invariants.md) and [boot and rollback](../../human/cookbook/neko5-desktop.md). Use `just inspect` or `nix eval`. Compare `nix store diff-closures OLD NEW`. Run `nix flake update osu-lazer` separately. Review `flake.lock`. Keep settings writable.

```sh
just check
just check neko5-dbus-activation-contract
just check jay-config-schema
just realise nixosConfigurations.neko5.config.system.build.toplevel
just closure-audit > closure.json
just closure-why
```

Use each owner's `services.dbus.packages`. Keep workarounds on neko5. Count each NAR once. Daily keeps Steam and GameMode, excludes Parsec launcher, xclip and Gamescope helpers.

## Fresh login

- Check `journalctl -b -t dbus-broker-launch`, `systemctl --user is-active graphical-session.target`, keyring unlock and `ssh-add -l` (may fail without identities). Verify SSH. Test unique bindings, Rofi run/drun, terminals, weights and IME across reload. Quit Jay. Scopes must exit and SSH survive.
- Test EAP, hidden networks, masking, captive portals, reconnect, Ethernet preference, IPv4/6, DNS, MagicDNS, Tailnet SSH both ways and remote builds.
- Check `xdg-mime query default inode/directory`, `dua i`, `lg`, `osu-lazer %F`, beatmaps, skins, ZIP, Ark, USB, trash, recents and remote URIs.

## Check clipboard delivery

Run in focused Alacritty outside then inside Herdr. Paste both lines in Firefox. Test local and remote copy, Super+V, 20 open/cancel cycles and multi-output frozen capture against full capture for timing, cursor, resolution and color.

```sh
printf '\033]52;c;%s\a' "$(printf 'Herdr clipboard 日本語\nsecond line' | base64 -w0)"
```

## Audit desktop activity

Run from neko7.

```sh
ssh neko5 'python3 /home/tenzyu/.nixfiles/modules/ops/desktop/memory-snapshot.py'
```

Run as the desktop user on neko5.

```sh
just jay-audit
just desktop-paths > paths-idle.json
just desktop-audit 30 > before.json
just desktop-audit-wakeups 30 > before-wakeups.json
just portal-audit 30
busctl --user list --no-legend
```

Settle five minutes. Sample three times 30 seconds apart. Match generation, devices, apps, power and temperature. Repeat with picker, sharing and clipboard. Compare readable PSS, anonymous and kernel memory, CPU and switches. Keep caches intact. Never sum ancestors. Enable schedstat. Wakeups need perf. Check coverage. Treat PSI as telemetry only. Missing peers cannot exclude use. Time first useful response. Audit portal headers only without sudo. Never collect payloads. Review IDs before sharing.

Disconnect external displays. Disable overlays, capture and instrumentation for timing. Record scanout, flips, Draw/Update, p95/p99 frame times, input and thermals. Require independent physical latency evidence. Measure before changing quantum, RT priority, GPU clocks, flip margin, i915 or governor policy.
