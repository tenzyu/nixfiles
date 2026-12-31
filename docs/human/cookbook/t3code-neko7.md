# Run and recover T3 Code and Codex on neko7

## Ownership and scope

Keep one loopback service, Home Manager's `t3code-neko7` unit `t3code-neko7.service`.
Deploy the independent nixos-unstable T3 CLI profile via [workload releases](workload-releases.md).
Use Home Manager's `codex` (`pkgs.llm-agents.codex` pinned in `flake.lock`).

With monitoring enabled, only disabling the local service removes the
`t3-control-plane` probe and Grafana link. Disabling the Tailnet route keeps both.

## Antigravity on T3

The [T3 profile](workload-releases.md#t3) includes the pinned `llm-agents.antigravity-cli`.
After an approved profile release, open Settings → Providers → Antigravity on neko7.
Use PATH discovery and enable the instance. Sign in with your Google account.
Leave the custom executable blank. A managed download or a direct store binary
can bypass the profile wrapper. Finish browser consent in T3 and keep callback
URLs private. Each instance has its own credentials.

The launcher refuses to overwrite existing user files. Preserve any conflicting
file and review its ownership before retrying. Use `headroom_retrieve HASH`
for compressed log evidence. Set `AGENT_HOOKS_OBSERVE_ONLY=1` to log Antigravity
orchestration hook decisions without enforcing them, or `AGY_DELEGATE_BARRIER=0`
to receive every parallel delegate wake immediately.
See [verification](../../agent/playbooks/t3code-neko7.md#antigravity-after-an-approved-release).

## Automatic Headroom compression

[Headroom](../../../modules/features/development/headroom.nix) starts before T3.
Antigravity can use this service with Codex disabled.
The [Codex adapter](../../../modules/features/development/codex/integrations/headroom.nix)
also requires `codex-headroom`. Use managed Codex for CLI and app-server. Keep private
`model_providers.tenzyu.base_url` at codex-lb's `/backend-api/codex`.
See [host addresses](../../../modules/hosts/neko7/network/endpoints.nix).
Never run `headroom wrap` or edit T3 shadow homes.

At launch only `tenzyu` can use the ready proxy. Routing stays unchanged
unless the URL is local, the bearer token opaque, OpenAI login disabled,
and both extra headers and `mcp_servers.headroom` absent. The proxy forwards
`/v1/responses` to codex-lb. Upstream ChatGPT headers and JWTs can change.
Never override headers or authentication on the CLI.

Headroom can compress large results after RTK without downloading models.
Providers share `headroom_retrieve` within a process until restart clears memory.
Other local users can reach loopback. Never publish the listener.

App-servers retain launch settings. To bypass failure, obtain approval,
stop the proxy user service and start a fresh app-server. To remove the proxy,
disable `headroom` and apply the reviewed change. To turn off only the Codex
adapter, disable `codex-headroom`.

## Codex RTK hook

The system Codex configuration defaults `features.apps` to `false` on neko7.
Requests through the proxy do not require a separate ChatGPT Apps sign-in
for `codex_apps`. Headroom and explicitly configured MCP servers keep their own settings.
After approved activation, start a fresh Codex app-server and check that
`codex features list` reports `apps` as false. Keep existing credentials intact.

Each managed account needs Codex for the [system hook](../../../modules/features/development/codex/integrations/rtk.nix).
Enable RTK for command rewrites. [Verify rewrites](../../agent/playbooks/t3code-neko7.md#rtk-after-approved-activation).
Use `rtk bypass` for original output.

Preserve `~/.codex/config.toml`, unrelated hooks, trust, authentication and
provider state. NixOS leaves shadow homes and user enrollment alone.
Never use `--dangerously-bypass-hook-trust` or enroll per-home RTK trust.

## Preflight before approval

Obtain explicit approval before live edits or activation.

1. For unmanaged `/etc/codex/config.toml` or another system hook owner, stop.
   Merge reviewed settings into typed TOML first.
2. Inspect `~/.codex/hooks.json`, `~/.codex/AGENTS.md`, `~/.codex/RTK.md`,
   `~/.config/rtk/config.toml` and `.hm-backup` destinations.
   Back up privately without overwriting. Test restoration.
3. Before activation, retire only existing user RTK registration. If RTK is the only hook,
   move `~/.codex/hooks.json` intact to private backup outside discovery paths.
   Otherwise remove only Bash `rtk hook codex` in reviewed JSON. Preserve groups
   and metadata, validate and replace atomically. Recheck reindexed hooks
   without granting trust.
4. Check provider shadows for stale private RTK copies and dangling links.
   Let T3 recreate them.

During and after cutover, never run live `rtk init` or `rtk init --uninstall`
or write through shadow symlinks. Change pins or exclusions in Nix.

## Verification

[Run isolated checks](../../agent/playbooks/t3code-neko7.md#verification) before approval.
Verify live behavior only after approved activation.

## Preconditions for activation

Check version and listener with `just t3-info`. Before first install, confirm
port availability with `ss -lntp "sport = :$(just t3-info | jq -r .port)"`.
Review `just build` or `just realise nixosConfigurations.neko7.config.system.build.toplevel`.
Keep the system on failure. Never switch or reboot automatically.
Get separate user approval for OS activation.

## After activation on neko7

```sh
just t3-status
```

`codex --version` checks only the binary. Run `codex login` as `tenzyu`, never
root. Use a supported headless method if needed. Reuse login in
**Settings > Providers > Codex > Configure manually**.
Keep credentials out of Nix sources and journals.

## Remote access

`t3code-tailnet` declares Tailnet-only HTTPS on 8445. Tailscale persists
Serve routes. The oneshot has no boot target. Pair clients and approve providers separately.

1. Compare private `tailscale serve status --json` output with the 8445 declaration.
   From the intended Tailnet client, GET the HTTPS root on 8445 with TLS verification.
2. If missing after approved activation, check client ACLs, certificate, target
   and other route owners. Save a private Serve snapshot.
3. With route-change approval and one writer, run
   `sudo systemctl start t3code-tailnet.service`. Matching state succeeds and
   other ports remain intact. On failure inspect conflicts or Funnel endpoints.
   Compare snapshots and repeat the client GET.

## Run a development request

Follow the [checkout and replay procedure](../../agent/playbooks/t3code-neko7.md#run-a-development-request).

## Troubleshoot provider probes

Check local provider status before changing authentication. For `Codex app-server`
timeouts with valid credentials, T3 suggests `T3CODE_CODEX_PROBE_TIMEOUT_MS=60000`
for diagnosis.

## Rollback

### Codex RTK recovery

Keep writers stopped. Revoke system trust first. Disable `codex-rtk` in
`modules/hosts/neko7/configuration.nix`, rebuild and get activation approval.
After activation, verify that the system hook is gone in a fresh Codex app-server.

Home Manager still manages [`~/.codex/AGENTS.md`](../../../modules/features/development/codex/integrations/context.nix)
if CCE, Graphify or Headroom remains enabled. Check that the guide retains
their instructions and omits `rtk bypass`. Verify ownership of
`~/.config/rtk/config.toml` separately. The [`rtk` feature](../../../modules/features/development/rtk.nix)
manages it independently of `codex-rtk`.

Check for intervening edits. Restore only displaced originals from private
backups after confirming that each file's current owner has released it.
Generation rollback cannot restore moved files. Before enabling the hook
again, confirm that no user RTK registrations remain.

### T3 and remote access

Revert the restore unit and activate with approval. Preserve the independent
8445 route. If approved restoration added it, compare the saved snapshot.
Get approval before removing only that root with `tailscale serve --https=8445 off`.

For application rollback, disable `t3code-neko7` and `codex.enable` in
`modules/hosts/neko7/configuration.nix`. Get approval before rebuilding and
activating the prior configuration. For a temporary stop, run

```sh
systemctl --user stop t3code-neko7.service
```

Stop or disable the unit before another T3 service uses its port or state
directory. Preserve `~/.t3` and Codex credentials for recovery. NixOS owns neither.

## Evidence and limits

- [T3 remote access](https://github.com/pingdotgg/t3code/blob/main/docs/user/remote-access.md)
- [T3 background service](https://github.com/pingdotgg/t3code/blob/main/docs/user/background-service.md)
- [T3 Codex provider](https://github.com/pingdotgg/t3code/blob/main/docs/user/providers-codex.md)
- [nixpkgs T3 wrapper](https://github.com/NixOS/nixpkgs/blob/nixos-unstable/pkgs/by-name/t3/t3code/package.nix)
- [Existing OpenCode/direnv](opencode-devshells.md)
