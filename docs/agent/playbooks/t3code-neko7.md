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
just check agent-harness-core
```

The default checks use a protocol fixture. For a real release, run this in
a clean isolated nixfiles checkout with a trusted harness checkout. Both
adapters then use the same committed package under a disposable HOME.

```sh
repo=$HOME/dev/agent-harness
nix build --no-link --no-update-lock-file --expr '
  {tree, ref}: let
    checks = (builtins.getFlake tree).checks.x86_64-linux;
    release = builtins.getFlake ref;
    test = drv: drv.overrideAttrs {
      harnessRelease = release.packages.x86_64-linux.default;
      realHarness = "1";
    };
  in [release.checks.x86_64-linux.unit-tests (test checks.t3-antigravity) (test checks.codex-rtk-artifacts)]
' --argstr tree "git+file://$PWD?rev=$(git rev-parse HEAD)" \
  --argstr ref "git+file://$repo?rev=$(git -C "$repo" rev-parse HEAD)"
```

Run `just check headroom` for the standalone proxy and `just check codex-headroom`
for Codex routing, fallback and MCP retrieval.
For [T3 changes](../../../modules/features/t3code/), run `just check t3-serve`,
`just check workload-admission` and `just check t3-antigravity`.

Only a signed-in turn can verify that agy loads the guide, invokes the hooks
and passes their results to the model.

### Antigravity after an approved release

Check PATH discovery in provider settings. Start a fresh thread in each signed-in instance.
Verify the hook notice on `git status` and original output on
`git status --porcelain`. Confirm CCE, Graphify, diff-blast and the Git hook
path in that environment. Check the private hook audit for repeated reads,
then recover a synthetic compressed log by hash. Never exercise a dangerous
command against a live shell. Repeat these checks for every new instance.

Verify the orchestration hooks in a signed-in turn. Run a planning turn with a
plan larger than 1500 bytes, confirm the `exit_plan_mode` overwrite notice and
check that the matching `scratch/plan-*.md` backup contains the full plan.
Launch a 2-delegate parallel batch, confirm `audit.jsonl` records one
`delegate_barrier` termination on 1/2 completion, and verify both result bodies
appear when 2/2 wakes cleanly. Call `task_status` for one inlined completed
task and confirm the hook denies the duplicate read.

### RTK after approved activation

Start fresh T3 app-servers and threads. Check that `configRequirements/read` reports
`apps`, `plugins`, `remote_plugin` and `plugin_sharing` as false under
`requirements.featureRequirements`. Verify that `codex -c features.plugins=true features list`
still reports `plugins` as false. Confirm the thread lists ordinary skills and
omits remote plugin skills. Manual harness commands use hooks. Check the
[T3 command menu](../../human/cookbook/t3code-neko7.md#harness-releases)
and confirm ordinary provider skills remain discoverable.

1. Check for one `UserPromptSubmit` and one unfiltered `PreToolUse` hook in `/etc/codex/config.toml` and the
   four-line shared guide in `~/.codex/AGENTS.md`. Confirm the guide
   mentions `rtk bypass` without importing `RTK.md` and limits automatic local commits to verified task changes.
2. In `codex app-server`, check that `hooks/list` reports `source: "system"`,
   `isManaged: true`, `trustStatus: "managed"` and `enabled: true` for RTK.
3. Request bare `git status` with an available Codex provider. Verify one
   rewrite to `rtk git status` in the hook event or audit log (`RTK_HOOK_AUDIT=1`).
   Neither registration nor the visible command confirms a rewrite. Repeat in a native
   subagent and a managed shadow home. Check that `bunx biome check .` and
   `pnpm lint` run unchanged.
4. Check `command -v harness` and run `python3 -B checks/deployment.py` in the harness checkout. Check `harness release status`. Submit `$orchestrator` in a test thread. Confirm that a direct file read is denied there and permitted in a separate worker session. Submit `$orchestrator-off` to resume ordinary work. An explicit `AGENT_ROLE=orchestrator` remains in force.
5. Confirm private authentication, unrelated hooks and instructions remain intact.

### Headroom after approved activation

Check `systemctl --user status headroom` and `codex mcp get headroom`.
Readiness alone proves neither routing nor savings. In a fresh T3 thread
and a child using `tenzyu`, compare proxy `/stats` counters before and after
a large, non-sensitive tool result. Confirm an upstream response and retrieve
a compression marker.

Report unavailable provider modes and child runs as unverified. Omit credentials
and real command logs from receipts.
