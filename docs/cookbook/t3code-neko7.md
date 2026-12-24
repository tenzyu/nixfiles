# Run and recover T3 Code and Codex on neko7

## Ownership and scope

Deploy the native runtime profile using [workload releases](workload-releases.md).

The neko7 Home Manager feature `t3code-neko7` enables a dedicated
`t3code-neko7.service` user unit (loopback 127.0.0.1:3773) and exposes the T3 CLI through its independent native Nix runtime profile. The runtime artifact contains T3 from nixpkgs-unstable, and Codex comes from the Home Manager `codex` feature (pkgs.llm-agents.codex, pinned in flake.lock), not from the runtime profile.

The declarative systemd unit owns T3; do not install a second T3 service.

## Automatic Headroom compression

On neko7, [codex-headroom](../../modules/60-integrations/development/codex-headroom.nix)
starts a loopback-only user service before T3. Use the usual Home Manager
`codex` executable for the CLI and T3 app-server. Leave the private
`model_providers.tenzyu.base_url` pointing at the existing codex-lb
`/backend-api/codex` endpoint. Both addresses come from the
[host network declaration](../../modules/00-hosts/neko7/network.nix).
Do not run `headroom wrap` or edit a T3 shadow home.

The launcher checks readiness and redirects only the tenzyu provider with
the existing local URL, an opaque bearer token, OpenAI login disabled and
no extra provider headers. The stock proxy forwards Responses to codex-lb
via `/v1/responses`. ChatGPT account headers and JWTs can select a different
upstream, so those configurations keep their original route. An existing
`mcp_servers.headroom` entry also leaves the setup untouched. Do not add
account headers or change authentication through command-line overrides
while using the proxy.

Headroom can compress large tool results after RTK. The recovery tool
`headroom_retrieve` is shared across providers in the same Codex process
so a provider switch can still resolve earlier markers. Other provider
URLs stay unchanged. The proxy skips model downloads and keeps recovery
data in memory until restart. Other local users can reach the loopback
listener. Do not publish it.

Run `nix build -L --no-link .#checks.x86_64-linux.codex-headroom` for the
isolated WebSocket test. After approved activation, check
`systemctl --user status headroom` and `codex mcp get headroom`. In a fresh
T3 thread and a child using the tenzyu provider, compare the proxy's `/stats`
counters before and after a large, non-sensitive tool result.
Verify the upstream still answers and a compression marker can be retrieved.
A ready service alone proves neither routing nor savings.

If the proxy is unavailable at launch, Codex keeps its original route.
An already running app-server retains its launch settings. For recovery,
stop the user service with approval and start a fresh app-server. To remove
the integration, disable `codex-headroom` and apply the reviewed change.
This leaves the RTK hook and private provider settings intact.

## Codex RTK hook

The neko7 NixOS feature `codex-rtk` owns `/etc/codex/config.toml` with one
system-managed `PreToolUse` Bash hook. The hook runs an absolute guard script
that checks the effective account with `id -un` and only then execs the pinned
RTK handler. Codex reports it as `source: "system"`, `isManaged: true` and
`trustStatus: "managed"`, so every T3 Codex provider, shadow home and native
subagent inherits the same rewrite without per-home trust state.

The existing Home Manager `codex` feature receives two generated links when the
host enables `codex-rtk` and the user selects both `codex` and `rtk`:
`~/.codex/AGENTS.md` imports `~/.codex/RTK.md` by absolute path, and `RTK.md`
contains the pinned RTK command-output contract and `rtk bypass` recovery. The
`rtk` feature owns `~/.config/rtk/config.toml`, including the current Biome and
project lint exclusions and the explicit telemetry refusal.

Codex and T3 retain user `~/.codex/config.toml`, unrelated hooks, trust
records, authentication and provider state. NixOS does not write into shadow
homes or enroll user hooks. Never enable `--dangerously-bypass-hook-trust` or
per-home trust enrollment for RTK.

Scope: the system hook applies to eligible managed users that select both
`codex` and `rtk` (on neko7, `tenzyu`). Other accounts exit successfully with
empty stdout, including a spoofed `USER`. Disabling `codex-rtk` removes the
system hook and both instruction links while preserving independently selected
`codex` and `rtk` packages and settings. Disabling T3 alone leaves the Codex CLI
integration intact.

## Preflight before approval

Do not activate or change live files without explicit approval.

- Inspect `/etc/codex/config.toml`. Stop if an unmanaged file or a different
  system hook owner exists; consolidate any reviewed system settings into the
  typed TOML input first.
- Inspect `~/.codex/hooks.json`, `~/.codex/AGENTS.md`, `~/.codex/RTK.md` and
  `~/.config/rtk/config.toml`, plus any existing `.hm-backup` destinations.
  Back up affected files privately with no overwrite and verify restoration.
- Retire only the user RTK registration before activation:
  - If `~/.codex/hooks.json` contains only the RTK hook, move the file intact to
    a private backup outside every discovery path.
  - If it contains other hooks, remove only the Bash `rtk hook codex` command
    with a reviewed JSON edit, preserve other groups and metadata, validate, and
    replace atomically.
  - Recheck trust for any reindexed hooks without granting new trust. Leave an
    absent entry alone.
- Check existing T3 provider shadows for stale private RTK copies or dangling
  links and let T3 rematerialize them through its normal lifecycle.
- Do not run live `rtk init` or `rtk init --uninstall` during cutover or after
  adoption, and do not write through a shadow symlink. Change the pinned RTK
  package or exclusions in Nix instead.

## Verification

Build the focused checks before approval:

```sh
nix build --no-link .#checks.x86_64-linux.rtk-rewrites
nix build --no-link .#checks.x86_64-linux.codex-rtk-artifacts
nix build --no-link .#checks.x86_64-linux.framework.suites.codex-rtk
nix build --no-link .#checks.x86_64-linux.codex-rtk
```

`rtk-rewrites` covers the exclusions, telemetry refusal, read-only global init
and the prompt control. `codex-rtk-artifacts` validates the generated TOML and
Markdown. The VM check proves system trust in `codex app-server` `hooks/list`,
account selection in the guard, and one rewrite in a scripted `codex exec` turn.

After approved activation, start fresh T3 app-servers and threads and verify:

- `/etc/codex/config.toml` contains the `PreToolUse` Bash hook and
  `~/.codex/AGENTS.md` contains the absolute `@/home/tenzyu/.codex/RTK.md`
  import; `~/.codex/RTK.md` contains `rtk-owned`, `# Command output` and
  `rtk bypass`.
- `codex app-server` `hooks/list` reports the RTK hook with `source: "system"`,
  `isManaged: true`, `trustStatus: "managed"` and `enabled: true`.
- In a fresh `codex_tenzyu` or `codex_nexus` thread, request bare `git status`
  and confirm the Codex hook event or an RTK audit entry (`RTK_HOOK_AUDIT=1`)
  records one rewrite to `rtk git status`, not only the visible command. Repeat
  in a native subagent and in a managed shadow home. Confirm `bunx biome check .`
  and `pnpm lint` stay native.
- Confirm private authentication and unrelated hooks or instructions are
  unchanged.

Report any unavailable provider mode or child run as unverified. Keep
credentials and real command logs out of receipts.

## Preconditions for activation

- If you install T3 for the first time, check that port 3773 is free. Otherwise, identify the process that owns the port:
  `ss -lntp | grep ':3773' || true`
- Confirm Codex and T3 are available from the pinned lock:
  `nix eval --raw .#nixosConfigurations.neko7.pkgs.unstable.t3code.version`
- Inspect pending NixOS changes with `just build` (or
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

Use the native node-level Serve route; preserve other routes.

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

### Codex RTK recovery

On failure keep writers stopped. Remove the system grant first by disabling
`codex-rtk` in `modules/00-hosts/neko7/configuration.nix`, rebuild, and activate
only after approval. Verify the system hook and both managed links are gone,
then restore only the displaced originals from private backups after checking
for intervening edits. A generation rollback cannot restore moved files.

Repeating adoption should find zero user RTK registrations and the same two
managed targets.

### T3 and remote access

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
