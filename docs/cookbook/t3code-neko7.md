# Run and recover T3 Code and Codex on neko7

## Ownership and scope

For the independent runtime deployment and first cutover, follow the [workload migration procedure](compute-workload-migration.md). The earlier observations below are historical, not proof of profile activation.

The neko7 Home Manager feature `t3code-neko7` enables a dedicated
`t3code-neko7.service` user unit (loopback 127.0.0.1:3773) and exposes the T3 CLI through its independent native Nix runtime profile. The existing `codex` feature installs the subscription-oriented Codex launcher. T3, Codex and RTK come from the same `llm-agents.nix` revision pinned by `flake.lock`.

This is a *new* server with its own T3 state, not a migration of existing
OpenCode sessions. Do not run T3's own `t3 service install` for this server.
The declarative unit already manages it. The old OpenCode service and
`opencode-direnv` feature are not modified.

## Preconditions for activation

- If you install T3 for the first time, check that port 3773 is free. Otherwise, identify the process that owns the port:
  `ss -lntp | grep ':3773' || true`
- Confirm Codex and T3 are available from the pinned lock:
  `nix eval --raw .#packages.x86_64-linux.neko7-t3-runtime.drvPath`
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

## Subscription-only agent runtime

This host uses the pinned `llm-agents.nix` packages for T3 Code, Codex and RTK.
The runtime profile has one Codex launcher; T3's bundled alternative-provider
PATH is disabled. The existing service identity, loopback binding, Tailnet
route, home directory and mutable Codex login state are retained.

Use T3 Settings → Providers → Codex → Configure manually / existing CLI.
Select the runtime-profile `bin/codex`, not a separately downloaded binary
or T3's ChatGPT Account Connection. The latter does not expose the same
Fast controls or quota windows. Sign in to the Business workspace with
`codex login` as the service user. Do not set an API key or custom provider.

The root-owned `/etc/codex/requirements.toml` requires ChatGPT login and the
OpenAI provider, and supplies Astra medium as the managed new-thread
default. Explicit thread settings can select high. User/project settings
remain mutable; inspect existing providers and config before migration.
The launcher's Fast default ends at 2027-01-01 00:00 JST (conservative local
cutoff). New launcher invocations then default to Standard. Restart active
Codex/T3 sessions and select Standard in previously saved threads after the
cutoff; a saved or explicit service-tier selection can override a default.

**Billing boundary:** local login/provider constraints do not turn off
workspace credits. Before starting real inference, the workspace owner must
verify paid overage, automatic top-up/credit usage, and any paid resets are
disabled. Do not enable fallback providers. One active turn/agent at a time
is the initial operating policy, not a scheduler-enforced limit.

Use the following in an independent operator session after the approved
profile/host cutover:

```sh
profile="${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles/t3-runtime"
"$profile/bin/codex" --version
"$profile/bin/rtk" --version
"$profile/bin/codex-quota" snapshot --record
"$profile/bin/codex-quota" check --record
```

The read-only quota client starts a separate Codex App Server and calls
`account/read` and `account/rateLimits/read`; it never starts a model turn.
It verifies ChatGPT Business login, preserves all reported quota buckets,
and records only metering fields in
`${XDG_STATE_HOME:-$HOME/.local/state}/codex-quota/snapshots.jsonl` when
requested. Exit 0 from `check` means its conservative admission conditions
passed; exit 2 means deny (unknown allowance, quota reserve, paid credits or
a reached limit), exit 1 means a read failure. The default reserve is five
percentage points; override with `--reserve` only deliberately. This check
is advisory for T3 threads: it does not intercept T3 or automatically queue
turns, and cannot guarantee a long turn will not cross a quota threshold.
The server's billing controls remain authoritative.

For quota experiments use the same workspace, revision, task, acceptance
test and model effort. Capture before and after, with no overlapping Work
or Codex turns. Compare only matching quota buckets and reset timestamps;
the upstream percentages are rounded, so small changes may be invisible.
Use T3's native usage view for per-thread context/token reporting.

RTK is available in the runtime PATH. Its root-owned Codex PreToolUse hook
delegates simple Git status/diff/log commands to upstream RTK, but leaves
mutations, shell composition, redirection and other commands native, so
the Codex classifier sees their original forms. Use explicit `rtk`
commands for large build/test output when appropriate; keep raw logs and
exit status for evidence. Do not add broad writable roots or disable
approvals to make RTK tracking work.

Pinned p3-stack skills are individually linked into `~/.agents/skills/`
without running the installer. Existing conflicting files must be reviewed
rather than overwritten. Invoke selected skills on demand; do not activate
swarm/arena/autopilot or configure extra model providers by default.
MCP-NixOS is registered with a pinned executable in disabled state. Enable
only for Nix-specific work, e.g. `codex -c mcp_servers.nixos.enabled=true`,
or use the same launch argument for a dedicated T3 Codex instance. It
queries public indexes and may need network access; its results do not
replace evaluation against the repository's lock.

Headroom remains disabled: the default path sends OAuth requests directly
to OpenAI and uses Codex's native cache/compaction. An opt-in experiment
must compare end-to-end quota and acceptance results before enabling any
proxy; no credentials should be logged. Use existing neko7-exec loopback
and benchmark profiles and NixOS VM tests for specialized verification.
Hardware acceleration depends on the available /dev/kvm; do not grant
extra device access or enable nested virtualization implicitly.

Review the [official usage rules](https://help.openai.com/en/articles/20001516-managing-usage-with-gpt-6-astra-in-work-and-codex),
[Codex provider setup](https://github.com/pingdotgg/t3code/blob/main/docs/user/providers-codex.md),
[RTK Codex hook](https://github.com/rtk-ai/rtk/tree/develop/hooks/codex)
and [p3-stack](https://github.com/uzairansaruzi/p3-stack).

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
- [llm-agents T3 wrapper](https://github.com/numtide/llm-agents.nix/blob/main/packages/t3code/package.nix)
- [Existing OpenCode/direnv](opencode-devshells.md)
