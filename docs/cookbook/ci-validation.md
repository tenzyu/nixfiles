# Validation

Local operators and GitHub Actions build the same `checks.x86_64-linux` derivations.

Use a local checkout on neko7 for focused checks: `neko7-build submit .#checks.x86_64-linux.<name>`. Retrieve its status and logs before accepting the result. Keep the queued checkout unchanged. Use implementation PRs for review; do not publish verification-only refs. When integration is authorized, run aggregate CI on the actual `develop` tree. See [MCP](neko7-mcp.md) for job recovery.

Discover the current check registry and the actual aggregate admission plan rather than maintaining a second command catalog:

~~~sh
nix run .#operator -- validation-plan
nix eval --json .#checks.x86_64-linux --apply builtins.attrNames
nix build -L --no-link .#checks.x86_64-linux.framework
nix build -L --keep-going --no-link --option allow-import-from-derivation false .#checks.x86_64-linux.validation
~~~

Every registered check joins the ordinary aggregate by default. Only the named, reasoned deferred checks in [checks.nix](../../modules/10-foundations/checks.nix) are excluded (the aggregate itself cannot be a member). A missing deferred check name is an evaluation error. The plan is a projection of the same membership used to construct the aggregate, not an independently maintained inventory. Stateful and expensive checks remain callable by their native names; the CI workflows own when they run. A deferred check is not a pass. Desktop artifact checks are independently owned by the application-scope, clipboard, capture and notification contracts, so launcher verification does not pull the capture build into its dependency graph.

Framework unit and configuration suites are the direct Nix files in [tests/framework](../../tests/framework/). Each returns nonempty native `lib.runTests` cases and is admitted automatically, including case names without the `test` prefix. Fixtures live in `fixtures/`. Do not add a separate suite manifest or a test selection list. The `framework` check is the aggregate; for a focused iteration build `.#checks.x86_64-linux.framework.suites.<suite>` (for example `features`), which uses the same suite without evaluating unrelated cases.

Nix derivation dependencies and substitution replace source-diff-based test selection. Use the same checks at different admission boundaries:

| Boundary | Evidence due |
| --- | --- |
| Local change | Relevant native check on neko7; no verification-only remote ref |
| PR to develop | Aggregate validation, MCP lifecycle VM, compute integration |
| PR to another feature branch | Aggregate validation and MCP lifecycle VM; dispatch compute integration if needed |
| Push to develop | Aggregate validation, stateful MCP VM checks, compute integration |
| PR to main or push to main | Same integration evidence on that candidate |
| On demand | Dispatch either workflow on the selected ref; use the relevant native check locally for earlier feedback |

A PR that changes a privilege boundary, state migration, workload lifecycle or VM behavior needs relevant integration evidence before merge; run that check on the local candidate or dispatch the workflow. A skipped or absent job is deferred evidence, not a pass. A dispatch on a feature branch checks its head, not the PR merge commit. Verify the actual integrated tree on develop before promoting or activating it.

Each workflow cancels superseded runs for the same event and ref; a manual audit does not cancel a push or PR run. No source-path selector is needed. Never interpret a substituted check as a fresh hardware measurement. NixOS machine tests use native `runNixOSTest`; `nix flake check` runs all declared checks when requested. Evaluation does not build, boot or activate a system.

When you set `cache_strict=true` in GitHub Actions, the workflow runs the signed SplitCast cache copy audit. The audit verifies the pinned outputs and closure in an isolated store. It does not test the live neko7 daemon. The source-owned substituter and signing key are scoped to the enabled consumer role. No external cache availability probe is an ordinary PR gate; `checks.x86_64-linux.splitcast-cache-cli` checks syntax, help and rejection of invalid arguments offline.

Add regression tests for local behavior or privilege contracts not covered upstream. Prefer a native option override, a negative fixture, or a real protocol test that falsifies the contract. Fixed values and order are justified only when the behavior or policy depends on them. Do not mirror implementation literals as an independent configuration catalog.

## Catppuccin source updates

The Firefox, Starship and palette assets are snapshots of the locked upstream
package outputs. Evaluation reads these source files instead of realizing theme
derivations. Other Catppuccin sources retain their upstream identities.

After updating the Catppuccin input or its internal nixpkgs input, run
`bash scripts/desktop/refresh-catppuccin-assets.sh` on x86_64-linux and review
and stage `assets/catppuccin/` together with `flake.lock`. The module rejects
a snapshot whose source hashes do not match the lock. The refresh may compile
Whiskers once; normal evaluation does not run the refresh. The ordinary
validation gate forbids import from derivation, not normal build dependencies.
