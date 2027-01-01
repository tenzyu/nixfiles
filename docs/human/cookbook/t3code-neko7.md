# Run and recover T3 Code on neko7

Keep one loopback user unit, `t3code-neko7.service`. Use the [T3 profile](workload-releases.md#t3) and user profile Codex. Only disabling local T3 removes its monitoring probe and Grafana link.

## Harness releases

Before the first approved activation, initialize as tenzyu from a trusted
checkout with the new command catalog. Run from nixfiles with approval for
the user profile change. This also migrates an old bootstrap selection before
the native profile removes its managed link.

```sh
launcher=$(nix build --no-link --print-out-paths .#nixosConfigurations.neko7.config.local.profiles.tenzyu.local.agentHarness.package)
"$launcher/bin/harness" release init ~/dev/agent-harness
"$launcher/bin/harness" release status
```

Initialization builds committed HEAD and its tests, preserves the current
selection and installs a manager in `~/.local/state/agent-harness/manager`.
A fresh install selects the tested release. If the preserved release still
uses skills, switch to a command-based release before retiring the old links.
Use the launcher path above until activation puts the new wrapper on PATH.

```sh
harness release update ~/dev/agent-harness
harness release status
harness release switch
```

Check the pending revision before switching. To recover, use
`harness release rollback` and inspect status. Keep previous Nix profile
generations. Re-run `harness release init ~/dev/agent-harness` to repair or
refresh the manager. If selection and profile disagree, inspect both before
changing either. System rollback does not roll back the user release.

T3 reads `selected/share/agent-harness/composer.json` under the same state
directory. Allow five seconds for an open client to refresh after a switch.
A missing or invalid catalog leaves native completions available.
After activation, select `$guide-scout` and `/play-feature` in a draft. Expect `[child:guide:scout]` and `[playbook:feature]`. Cancel the draft. These suggestions require no generated provider skills.

## Preconditions for activation

Run [isolated checks](../../agent/playbooks/t3code-neko7.md#verification) and `just t3-info`. Before installation check the port with `ss -lntp "sport = :$(just t3-info | jq -r .port)"`. Review `just build` or `just realise nixosConfigurations.neko7.config.system.build.toplevel`. Stop on failure. Get separate approval for live edits, activation and reboot.

After activation run `just t3-status`. Check the binary with `codex --version`. Run `codex login` as tenzyu, never root. Reuse login in Settings → Providers → Codex → Configure manually. Keep credentials out of Nix and logs. For timeouts with valid local login try `T3CODE_CODEX_PROBE_TIMEOUT_MS=60000`.

## Codex RTK hook

Each managed account needs Codex. Enable RTK for rewrites. Stop on unmanaged `/etc/codex/config.toml`, unmanaged `/etc/codex/requirements.toml` or competing hooks. Resolve ownership in typed TOML first. Back up privately and test restore. Preserve `~/.codex/config.toml`, other hooks, trust and credentials. Never enroll per-home trust, use `--dangerously-bypass-hook-trust`, run live `rtk init` or `rtk init --uninstall`, or edit T3 shadow homes. Keep pins and exclusions in Nix.

The system requirements disable ChatGPT Apps and plugins for every Codex account. Start a fresh app-server. Check `codex features list` for `apps`, `plugins`, `remote_plugin` and `plugin_sharing` set to false and [verify rewrites](../../agent/playbooks/t3code-neko7.md#rtk-after-approved-activation). Use `rtk bypass` for raw output.

## Antigravity and Headroom

After an approved release enable Antigravity via PATH in Providers. Leave the executable blank. Complete Google consent separately per instance. Keep callback URLs private and preserve conflicting files. Use `AGENT_HOOKS_OBSERVE_ONLY=1` for logging only or `AGY_DELEGATE_BARRIER=0` for immediate wakes. [Test each instance](../../agent/playbooks/t3code-neko7.md#antigravity-after-an-approved-release).

Headroom starts before T3. Retrieve compressed results with `headroom_retrieve HASH` before restart. Providers share memory. Other users can reach loopback. Never publish it.

Routing the managed Codex CLI and app-server requires `codex-headroom`. Keep private `model_providers.tenzyu.base_url` at codex-lb's local `/backend-api/codex`. Routing requires tenzyu, ready proxy, opaque bearer, OpenAI login disabled and no extra headers or `mcp_servers.headroom`. Never override authentication or headers or run `headroom wrap`.

On failure get approval, stop the proxy user service and restart the app-server. Disable `headroom` for removal or `codex-headroom` for Codex only.

## Remote access

`t3code-tailnet` declares persistent Tailnet-only HTTPS 8445. The restore oneshot has no boot target. Pair clients and approve providers separately.

1. Compare private `tailscale serve status --json` with the declaration. GET the 8445 HTTPS root from the intended Tailnet client with TLS verification.
2. If missing after approved activation, check ACLs, certificate, target and other owners. Save a private Serve snapshot.
3. With route approval and one writer run `sudo systemctl start t3code-tailnet.service`. Check conflicts and Funnel on failure. Compare snapshots, verify other ports unchanged and repeat the GET.

## Rollback

### Codex RTK recovery

Stop writers. Revoke system trust first by disabling `codex-rtk` in `modules/hosts/neko7/configuration.nix`. Rebuild, obtain activation approval and confirm hook removal in a fresh app-server. Check that `configRequirements/read` no longer reports the four system feature pins. With CCE, Graphify or Headroom enabled, check `~/.codex/AGENTS.md` retains their instructions without `rtk bypass`. Check separate RTK ownership of `~/.config/rtk/config.toml`.

Check intervening edits and owner release before restoring displaced originals from private backups. Generation rollback cannot restore moved files. Verify no user RTK registrations remain before re-enabling.

### T3 and remote access

Revert the restore unit and activate with approval. Preserve independent routes. Only if restoration added the root, compare the saved snapshot and obtain removal approval before `tailscale serve --https=8445 off`.

For a temporary stop run `systemctl --user stop t3code-neko7.service`. Stop or disable before reusing port or state. For rollback disable `t3code-neko7` and `codex.enable` in the host configuration. Get approval before rebuilding and activating the prior configuration. Preserve `~/.t3` and Codex credentials.
