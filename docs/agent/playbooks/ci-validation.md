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

- Register ordinary checks in `perSystem.checks` (public T1 by default). Register private import-store checks in `perSystem.patchedChecks`. Only [the private relay](../../../.github/workflows/private-relay.yml) runs `validation.patched` in CI.
- Declare exceptions beside their owners in `perSystem.relayChecks.<name>`. Choose `tier`, `host`, signed `caches` and any `paths` (exact files or directories ending in `/`). T0 covers static checks and host policy, T1 tests behavior, T2 runs integrations and T3 builds supply chain outputs. Package tests under `public/pkgs/<name>/test.nix` get T3 placement and paths automatically.
- Keep a reason and runner on `perSystem.deferredChecks`. The registry routes compute-host checks to neko7 T2 and marks both compute-host and stateful tests for KVM. Declare T2 paths to narrow an isolated host PR further. Wire neko5 build requirements through `system.checks`. Run affected integrations locally when possible, including `just check codex-rtk` and `just check splitcast-configs`.
- Put machine assertions in [hostContractsByHost.<host>](../../../modules/checks/host-policy.nix), fleet assertions in [hostContracts](../../../modules/checks/host-policy.nix) and extra [cacheInputs](../../../modules/ops/cache-delivery/default.nix) beside their owners.

## GitHub Actions

While the harness uses a local Git pin, Actions substitutes an evaluation-only
input during Nix setup. Run the [excluded targets](../../../todo.md) on neko7.
The local manifest and validation tiers include them.

Use `just relay-manifest` to inspect placement and `just check-ci` to test [selection](../../../modules/ops/ci-selection/test_plan.py). The [CI gate](../../../.github/workflows/ci.yml) publishes `relay-plan.json` for the checked-out SHA. Reproduce T0 and T1 with `just check validation.tiers.t0` and `just check validation.tiers.t1`. Run matrix entries individually with `just check NAME` or build the recorded package target.

The [planner](../../../modules/ops/ci-selection/plan.py) compares a PR merge with its first parent, including both sides of renames. Markdown-only PRs under docs or touching only the root README and AGENTS guides run the docs check. An isolated host PR runs scoped T0 and T1 farms, including shared static checks and host policy, plus that host's T2 integrations. The neko5 recovery VM runs for disk or Preservation changes. Host metadata, neko7 producer and builder declarations, mixed changes and pushes keep fleet coverage through T2.

T3 follows declared paths on PRs and on pushes to main and develop. Pushes compare the entire range since the previous SHA. Missing history, new branches, flake inputs and registry changes select all public T3 entries. A dispatch compares the selected commit with its first parent unless `full_supply_chain` is enabled. The daily run and full dispatch build all public entries, including independent workload artifacts and discovered images.

Before merging privilege, migration or lifecycle changes, obtain candidate integration evidence from CI, including MCP and [Btrfs recovery](../adr/0004-neko5-system-state.md) or the relevant compute integration. See [CI cache recovery](../../human/cookbook/ci-cache.md).

## Catppuccin source updates

After changing Catppuccin or its nixpkgs pin, run `bash modules/features/catppuccin/_catppuccin/refresh.sh` on x86_64-linux. Review and stage `modules/features/catppuccin/_catppuccin/` with `flake.lock`. Refresh can build Whiskers. Locked Firefox, Starship and palette snapshots avoid import from derivation during validation.

## Check operator commands

Choose `just check NAME` by [behavior](../../../modules/ops/system/). Use `inspection` for provenance and retirement, `operator-recipes` or `kernel-recipes` for CLI changes, `workload-images` for image names, `store-gc` for cleanup, `operator-substitution` for SSH-NG and `operator-interface` for contention and ROM output.

Prefer native recipes or packaged UIs with equivalent safeguards before adding parsers. Fixtures cannot verify live editors, daemon operations or activation.
