# OpenCode direnv

[Shell tests](../../../modules/features/opencode-direnv/_opencode-direnv/direnv.test.ts) require the nearest `.envrc` to be `Allowed`. Block load failures, unset JSON nulls and never cache exports. Diagnose locally with `direnv export json`. Never share its contents.

## Limits

- Only OpenCode shell commands receive the environment. OpenCode, MCP servers and LSP retain theirs.
- Changing directory keeps the initial environment. Start a new command with `workdir` or run `direnv exec /other/repository command`.
- Export variables for non-interactive use. Bash aliases and functions do not transfer.
- Renew approval after editing `.envrc`. Other watched files trigger rebuilds without renewed approval.

Use `nix develop -c` for a fresh shell. nix-direnv caches `nix print-dev-env --profile`. Preserve `.direnv/` and active GC roots during `nh clean` to avoid cold rebuilds. See [setup and verification](../../human/cookbook/opencode-devshells.md).
