# Nix trust boundary (neko5 / neko7)

## Policy

Keep `nix.settings.accept-flake-config = false` in `nix`. Never trust arbitrary
`nixConfig` globally to fix cache misses. See [nix.nix](../../../modules/features/nix/default.nix)
and [shared-caches.json](../../../modules/features/nix/shared-caches.json) for
shared providers and keys. [Public CI](../../../.github/workflows/ci.yml) uses
the signed Numtide and SplitCast profiles. Only the
[trusted main workflow](ci-cache.md#private-ci-binary-cache) gets private cache
identity. The isolated worker stays unenrolled. On deployed hosts, only capture
or production enables the [SplitCast provider](../../../modules/features/splitcast/_splitcast-cache.nix).

Granting `nix-access` gives the human account privileged daemon `trusted-users`
access. Treat it as a security decision.

`nix-remote-builder` trusts `nixbuilder` because `ssh-ng` builds use the
remote daemon. Daemon RPC remains privileged. OpenSSH `restrict` and a
forced dispatcher limit `neko5-nixbuilder.pub` to `nix-daemon --stdio`,
read-only telemetry or `nixfiles-retain-neko5-v1` for one existing neko5
system path. The key can replace one fixed [builder GC root](nix-remote-realisation.md#reuse-after-builder-gc).
It cannot select the link, open shells or PTYs, or forward connections.
Audit other keys and account access separately.

`ssh` manages the daemon and Tailnet firewall rule. Only
`modules/hosts/neko5/configuration.nix` declares `neko7-to-neko5`.
Before switching either host, compare generated keys with active sessions
and verify another authorized recovery route.

## Verification before activation

`host-policy` evaluates both hosts' policy, neko7's key restrictions and
neko5's `ssh-ng` configuration. CI leaves live SSH and builds untested.

After an approved switch, inspect SSH on neko7.

```sh
sudo grep -F 'nixfiles-builder-command' /etc/ssh/authorized_keys.d/nixbuilder
sudo sshd -T -C user=nixbuilder,host=neko7,addr=127.0.0.1 | grep -i authorizedkeysfile
```

Check the client policy on neko5.

```sh
nix config show --json | jq '."accept-flake-config".value'
```

Configuration alone cannot prove builder availability. Check job logs and
the negotiated SSH command. Remote activation requires access and rollback.

## Failure and rollback

Stop activation on handshake or SSH authorization failure or loss of a
previously accepted Flake workflow. Restore the prior NixOS generation
or SSH keys as needed. Rollback leaves mutable data unchanged.
Correct reproducible failures in feature policy.
