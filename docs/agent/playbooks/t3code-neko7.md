# Develop and verify T3 Code on neko7

## Run a development request

Use a clean local checkout. Review `.envrc` before approved `direnv exec . <command>`. Record the base, command and result per [repository rules](../../../AGENTS.md) and [validation](ci-validation.md).

## Verification

Before requesting [activation](../../human/cookbook/t3code-neko7.md#preconditions-for-activation), run the focused checks.

```sh
just check rtk-rewrites
just check codex-rtk-artifacts
just check framework.suites.codex-rtk
just check codex-rtk
```

Run `just check codex-headroom` for isolated WebSocket coverage.
For [T3 changes](../../../modules/features/t3code/), run `just check t3-serve`
for the listener, route restoration, monitoring and isolation from other endpoints, and `just check workload-admission` for profile readiness.

Run `just check t3-antigravity` for ACP initialization and a signed-out
session rejection. The check reads the generated guide and feeds synthetic
events to the configured hooks, including a local Headroom round trip.
Only a signed-in turn can verify that agy loads the guide, invokes those
hooks and passes their results to the model.

### Antigravity after an approved release

Check PATH discovery in provider settings. With the signed-in instance start
a fresh thread. Verify the hook notice on `git status` and original output on
`git status --porcelain`. Confirm CCE, Graphify, diff-blast and the Git hook
path in that environment. Check the private hook audit for repeated reads,
then recover a synthetic compressed log by hash. Never exercise a dangerous
command against a live shell. Repeat for a new instance before claiming parity.

### RTK after approved activation

Start fresh T3 app-servers and threads.

1. Check for one `PreToolUse` Bash hook in `/etc/codex/config.toml` and the
   three-line exploration guide in `~/.codex/AGENTS.md`. Confirm the guide
   mentions `rtk bypass` without importing `RTK.md`.
2. In `codex app-server`, check that `hooks/list` reports `source: "system"`,
   `isManaged: true`, `trustStatus: "managed"` and `enabled: true` for RTK.
3. Request bare `git status` with an available Codex provider. Verify one
   rewrite to `rtk git status` in the hook event or audit log (`RTK_HOOK_AUDIT=1`).
   Neither registration nor the visible command confirms a rewrite. Repeat in a native
   subagent and a managed shadow home. Check that `bunx biome check .` and
   `pnpm lint` run unchanged.
4. Confirm private authentication, unrelated hooks and instructions remain intact.

### Headroom after approved activation

Check `systemctl --user status headroom` and `codex mcp get headroom`.
Readiness alone proves neither routing nor savings. In a fresh T3 thread
and a child using `tenzyu`, compare proxy `/stats` counters before and after
a large, non-sensitive tool result. Confirm an upstream response and retrieve
a compression marker.

Report unavailable provider modes and child runs as unverified. Omit credentials
and real command logs from receipts.
