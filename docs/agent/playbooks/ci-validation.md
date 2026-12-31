# Run and register checks

Use an isolated checkout on neko7. The [MCP sandbox](../../human/cookbook/neko7-mcp.md) cannot verify host builds.

~~~sh
just revision
just validation-plan
just check framework.suites.features
just check
~~~

Use `.#` for worktree checks. `path:$PWD` includes untracked inputs that Git flakes omit. Review new sources with `git status --short` and stage those needed by the check.

Run `just check NAME` for one target. The [plan](../../../modules/checks/validation.nix) identifies patched and deferred checks. Record skips. Use `just check-all` for all declared checks.

On neko7, `just eval-checks` returns individual check derivation paths as JSON, including deferred checks. It requires 18 GiB available and a systemd user manager. The [iets client](iets.md) may fetch locked sources on first use. Set `IETS_OFFLINE=1` once its inputs are cached. Run `just check` separately for the `validation` aggregate and builds.

Record revision, environment, command, expected and actual results and skipped checks. Mark untested behavior unknown, keep failures in PR or CI history and require current hardware observations for physical claims. Obtain operational approval separately.

## Add a check

Keep interaction cases beside the feature in `perSystem.frameworkSuites.<suite>.<case>`, fixtures in subdirectories. Run [all suites](../../../modules/checks/_framework/) with `just check framework`. Simple selections and Preservation paths need only declarations.

- Register ordinary checks in `perSystem.checks`, CI import-store checks in `perSystem.patchedChecks`.
- For `perSystem.deferredChecks`, verify the actual runner. Stateful jobs use `validation.stateful`. Add [compute jobs or matrix entries](../../../.github/workflows/compute-host.yml) explicitly. Wire neko5 build requirements through `system.checks`. Run on-demand checks when changing their integration, including `just check codex-rtk` and `just check splitcast-configs`.
- Put machine assertions in [hostContractsByHost.<host>](../../../modules/checks/host-policy.nix), fleet assertions in [hostContracts](../../../modules/checks/host-policy.nix) and extra [cacheInputs](../../../modules/ops/cache-delivery/default.nix) beside their owners.

## GitHub Actions

`just check-ci` tests [selection rules](../../../modules/ops/ci-selection/test_plan.py). The [planner](../../../modules/ops/ci-selection/plan.py) considers both sides of renames. PRs test the merge result. Dispatches test the selected ref.

Only a PR confined to one host directory can select `validation.neko5` or `validation.neko7`. Both run formatting, architecture, docs, scoped host policy and [host-specific checks](../../../modules/checks/validation.nix). Changes to neko5 disk or Preservation declarations also run integrations. Host metadata, neko7 kernel producer and builder declarations, mixed changes and pushes keep fleet validation. Documentation alone and framework fixtures alone have separate small check sets.

Before merging privilege, migration or lifecycle changes, obtain candidate integration evidence from [Nix validation](../../../.github/workflows/nix-validation.yml) (including MCP and [Btrfs recovery](../adr/0004-neko5-system-state.md)) or compute integration. See [CI cache recovery](../../human/cookbook/ci-cache.md).

## Catppuccin source updates

After changing Catppuccin or its nixpkgs pin, run `bash modules/features/catppuccin/_catppuccin/refresh.sh` on x86_64-linux. Review and stage `modules/features/catppuccin/_catppuccin/` with `flake.lock`. Refresh can build Whiskers. Locked Firefox, Starship and palette snapshots avoid import from derivation during validation.

## Check operator commands

Choose `just check NAME` by [behavior](../../../modules/ops/system/). Use `inspection` for provenance and retirement, `operator-recipes` or `kernel-recipes` for CLI changes, `workload-images` for image names, `store-gc` for cleanup, `operator-substitution` for SSH-NG and `operator-interface` for contention and ROM output.

Prefer native recipes or packaged UIs with equivalent safeguards before adding parsers. Fixtures cannot verify live editors, daemon operations or activation.
