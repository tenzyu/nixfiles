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
for route restoration, `just check network-authority` for listener and monitoring
behavior, and `just check workload-admission` for profile readiness.

### RTK after approved activation

Start fresh T3 app-servers and threads.

1. Check for the `PreToolUse` Bash hook in `/etc/codex/config.toml` and the absolute
   `@/home/tenzyu/.codex/RTK.md` import in `~/.codex/AGENTS.md`. Expect
   `rtk-owned`, `# Command output` and `rtk bypass` in `~/.codex/RTK.md`.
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
