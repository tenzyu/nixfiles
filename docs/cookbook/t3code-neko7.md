# Run and recover T3 Code and Codex on neko7

## Ownership and scope

For the independent runtime deployment and first cutover, follow the [workload migration procedure](compute-workload-migration.md). The earlier observations below are historical, not proof of profile activation.

The neko7 Home Manager feature `t3code-neko7` enables a dedicated
`t3code-neko7.service` user unit (loopback 127.0.0.1:3773) and exposes the T3 CLI through its independent native Nix runtime profile. The existing `codex` feature installs the Codex CLI from the
`llm-agents.nix` revision pinned by `flake.lock`. T3 comes from the
`nixpkgs-unstable` input pinned by the same lockfile. The configuration does not update flake inputs.

This is a *new* server with its own T3 state, not a migration of existing
OpenCode sessions. Do not run T3's own `t3 service install` for this server.
The declarative unit already manages it. The old OpenCode service and
`opencode-direnv` feature are not modified.

## Preconditions for activation

- If you install T3 for the first time, check that port 3773 is free. Otherwise, identify the process that owns the port:
  `ss -lntp | grep ':3773' || true`
- Confirm Codex and T3 are available from the pinned lock:
  `nix eval --raw .#nixosConfigurations.neko7.pkgs.unstable.t3code.version`
- Inspect pending NixOS changes with `nh os build` (or
  `nix build .#nixosConfigurations.neko7.config.system.build.toplevel`).
- **Do not automatically switch or reboot.** The user must approve OS
  activation separately. If there is a build error, keep the existing system.

## After explicitly approved activation on neko7

```sh
systemctl --user status t3code-neko7.service
journalctl --user -u t3code-neko7.service -n 60 --no-pager
ss -lntp | grep ':3773'
curl --fail --silent --show-error http://127.0.0.1:3773/ >/dev/null
command -v codex
codex --version
```

A valid `codex --version` only verifies the binary. To authenticate, use
`codex login` as the normal `tenzyu` user (never root); T3 can use the
existing CLI login via Settings, then Providers, Codex and Configure manually.
For headless login, use the login method supported by the installed Codex CLI.
Do not copy credentials into Nix sources or journal logs.

## Remote access

The Home Manager service binds to `127.0.0.1:3773`. The neko7 system feature
`t3code-tailnet` declares the existing tailnet-only HTTPS route on port 8445.
Tailscale persists node routes. The NixOS oneshot has no boot target. Restoring
one missing route uses the native CLI and preserves the other Serve ports.
T3 client pairing and provider approvals remain separate.

The pinned Tailscale named-Service configuration does not restore the incumbent node-level Serve route. Use the existing node CLI and preserve other routes. [Prior evaluation and rationale](https://github.com/tenzyu/nixfiles/blob/12f85998d7e3a579702536ffcf441bd750f34060/docs/cookbook/t3code-serve-design.md).

To check the route without changing it, run `tailscale serve status --json` locally. Compare port 8445 with the feature declaration. Keep the raw inventory private. From the intended
tailnet client, GET the node's HTTPS root on 8445 with TLS verification enabled.

If a restore is needed after approved activation, confirm the intended client
ACLs, certificate, target and other route owners. Save a private copy of the Serve configuration before you change it. With a single writer during the restore window, use
`sudo systemctl start t3code-tailnet.service` **only with route-change approval**.
Matching state exits successfully. A conflicting or Funnel-enabled endpoint
fails for inspection. Review the before/after snapshots and repeat the client GET.
For a daemon-free rehearsal run `bash scripts/test-t3code-tailnet.sh` from the
nixfiles root.

## Run a development request

Inspect the repository and existing worktrees. Select a clean local checkout, review its `.envrc`, and use `direnv exec . <command>` for approved project environments. Keep the base revision, replay command and observed result in the work record. For nixfiles, follow [AGENTS.md](../../AGENTS.md) and the [validation guide](ci-validation.md). Do not create a remote branch or PR solely to run checks.

## Troubleshoot provider probes

If a Codex sign-in or provider probe fails, inspect the local provider status
before modifying authentication state. If `Codex app-server` probes time out
despite valid credentials, official T3 documentation describes
`T3CODE_CODEX_PROBE_TIMEOUT_MS=60000` as a targeted diagnostic setting.

## Rollback

Revert the configuration and activate it only after approval to remove the restore unit. Tailscale owns the route independently.
Preserve the incumbent 8445 route. If a later
approved restore added a previously absent route, compare the saved snapshot
and obtain approval before removing just its root with
`tailscale serve --https=8445 off`. Leave every other route in place.

To roll back the T3 application, disable `t3code-neko7` and `codex.enable` in
`modules/00-hosts/neko7/configuration.nix`. Obtain approval before you rebuild and activate the prior configuration. Alternatively stop only this unit
temporarily:

```sh
systemctl --user stop t3code-neko7.service
```

Stop/disable the new unit before configuring any different T3 service on the
same port or state directory. Do not delete `~/.t3` or Codex credentials;
their state is not owned by NixOS and may be needed for recovery.

## Evidence and limits

- [T3 remote access](https://github.com/pingdotgg/t3code/blob/main/docs/user/remote-access.md)
- [T3 background service](https://github.com/pingdotgg/t3code/blob/main/docs/user/background-service.md)
- [T3 Codex provider](https://github.com/pingdotgg/t3code/blob/main/docs/user/providers-codex.md)
- [nixpkgs T3 wrapper](https://github.com/NixOS/nixpkgs/blob/nixpkgs-unstable/pkgs/by-name/t3/t3code/package.nix)
- [Existing OpenCode/direnv](opencode-devshells.md)
