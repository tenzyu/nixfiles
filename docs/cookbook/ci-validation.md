# Validation

Local operators and GitHub Actions build the same `checks.x86_64-linux` derivations.

Use a local checkout on neko7 for focused checks: `neko7-build submit .#checks.x86_64-linux.<name>`. Retrieve its status and logs before accepting the result. Keep the queued checkout unchanged. Use implementation PRs for review; do not publish verification-only refs. When integration is authorized, run aggregate CI on the actual `develop` tree. See [MCP](neko7-mcp.md) for job recovery.

| Evidence | Native command |
| --- | --- |
| Typed adapter and pure Nix functions | `nix build -L --no-link .#checks.x86_64-linux.framework` |
| Host evaluation, trust, desktop policy | `nix build -L --no-link .#checks.x86_64-linux.host-policy` |
| Built desktop packages, clipboard, T3 Serve | `nix build -L --no-link .#checks.x86_64-linux.desktop-packages .#checks.x86_64-linux.clipboard .#checks.x86_64-linux.t3-serve` |
| Local Markdown links | `nix build -L --no-link .#checks.x86_64-linux.docs` |
| Aggregate validation (all focused checks) | `nix build -L --keep-going --no-link --option allow-import-from-derivation false .#checks.x86_64-linux.validation` |
| Home migration recovery (disposable machine) | `nix build -L --no-link .#checks.x86_64-linux.home-migration` |
| Compute integration | See [compute host](compute-host.md) and `checks.x86_64-linux` |

Nix derivation dependencies and substitution replace source-diff-based test selection. Both ordinary and compute integration workflows run for every pull request and every push to `develop`. This verifies the actual integration commit, including changes to shared modules and indirect dependencies. The ordinary validation workflow also runs on pushes to `main`. Ordinary checks may take longer on a cold runner. Never interpret a substituted test result as a fresh hardware measurement. NixOS machine tests use the native `runNixOSTest` framework. Use `nix flake check` on a compatible test host when all declared checks (including expensive VM tests) are intended. Evaluation does not build, boot, or activate a system.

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
