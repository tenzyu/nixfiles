# Validation

Local operators and GitHub Actions build the same `checks.x86_64-linux` derivations.

Use a local checkout on neko7 for focused checks: `neko7-build submit .#checks.x86_64-linux.<name>`. Retrieve its status and logs before accepting the result. Keep the queued checkout unchanged. Use implementation PRs for review; do not publish verification-only refs. When integration is authorized, run aggregate CI on the actual `develop` tree. See [MCP](neko7-mcp.md) for job recovery.

| Evidence | Native command |
| --- | --- |
| Typed adapter and pure Nix functions | `nix build -L --no-link .#checks.x86_64-linux.framework` |
| Host evaluation, trust, desktop policy and XWayland selection | `nix build -L --no-link .#checks.x86_64-linux.host-policy` |
| Built desktop packages, clipboard, T3 Serve | `nix build -L --no-link .#checks.x86_64-linux.desktop-packages .#checks.x86_64-linux.clipboard .#checks.x86_64-linux.t3-serve` |
| Jay generated configuration and clipboard protocol | `nix build -L --no-link .#checks.x86_64-linux.jay-config-schema .#checks.x86_64-linux.cclip-data-control` |
| Discord Phoenix launcher and VA-API runtime | `nix build -L --no-link .#checks.x86_64-linux.phoenix-runtime` |
| Local Markdown links | `nix build -L --no-link .#checks.x86_64-linux.docs` |
| Aggregate validation (all focused checks) | `nix build -L --keep-going --no-link --option allow-import-from-derivation false .#checks.x86_64-linux.validation` |
| Compute integration | See [compute host](compute-host.md) and `checks.x86_64-linux` |

Nix derivation dependencies and substitution replace source-diff-based test selection. Use the same checks at different admission boundaries:

| Boundary | Evidence due |
| --- | --- |
| Local change | Relevant native check on neko7; no verification-only remote ref |
| PR to develop (or another feature branch) | Aggregate validation |
| Push to develop | Aggregate validation, stateful MCP VM checks, compute integration |
| PR to main or push to main | Same integration evidence on that candidate |
| On demand | Dispatch either workflow on the selected ref; use the relevant native check locally for earlier feedback |

A PR that changes a privilege boundary, state migration, workload lifecycle or VM behavior needs relevant integration evidence before merge; run that check on the local candidate or dispatch the workflow. A skipped or absent job is deferred evidence, not a pass. A dispatch on a feature branch checks its head, not the PR merge commit. Verify the actual integrated tree on develop before promoting or activating it.

Each workflow cancels superseded runs for the same event and ref; a manual audit does not cancel a push or PR run. No source-path selector is needed. Never interpret a substituted check as a fresh hardware measurement. NixOS machine tests use native `runNixOSTest`; `nix flake check` runs all declared checks when requested. Evaluation does not build, boot or activate a system.

When you set `cache_strict=true` in GitHub Actions, the workflow runs the signed SplitCast cache copy audit. The audit verifies the pinned outputs and closure in an isolated store. It does not test the live neko7 daemon. The source-owned substituter and signing key are scoped to the enabled consumer role. No external cache availability probe is an ordinary PR gate; `checks.x86_64-linux.splitcast-cache-cli` checks syntax, help and rejection of invalid arguments offline.

Add regression tests for local behavior or privilege contracts not covered upstream.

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
