# OpenCode direnv integration design

## Execution path

[Shell integration tests](../../../modules/features/opencode-direnv/_opencode-direnv/direnv.test.ts) cover per-command environments. The plugin requires the nearest `.envrc` from the working directory to be `Allowed` because direnv export succeeds without changes for `Denied`. JSON `null` unsets variables. Load failures block execution.

## Cache and garbage collection

`nix develop -c` reconstructs the shell per command but reuses unchanged store contents. For repeated copies, check changed paths and GC.

Nix-direnv caches `nix print-dev-env --profile` under `.direnv/` with GC roots for the environment and flake inputs. Later exports reuse it without rerunning `nix develop`. The plugin never caches JSON. That would bypass file watches, environment-dependent exports and revoked approvals.

Tenzyudotcom adds `nix/*.nix` to automatic watches for `.envrc`, `flake.nix` and `flake.lock`. It prohibits automatic lock writes and fallback to stale tools on flake failure.

First loads and changed devShells can download packages. The subprocess captures cache logs. Diagnose failures locally with `direnv export json`. Never publish the JSON. It can contain secrets.

## Limits

- Only OpenCode shell processes receive the environment. MCP servers, LSP and OpenCode itself do not.
- Changing directory preserves the initial environment. For another repository, start a separate shell with `workdir` or use `direnv exec /other/repository command`.
- Export variables for non-interactive use. Bash aliases and functions do not transfer.
- Renew approval after `.envrc` changes. Other watches trigger rebuilds without separate approval.
- Removing `.direnv/` or its GC roots forces a cold rebuild. Preserve active roots with `nh clean`.

## Sources

- [OpenCode V2 shell hook contract](https://opencode.ai/v2/docs/build/plugins/server#shell)
- [OpenCode 2.2.1 shell implementation](https://github.com/anomalyco/opencode/blob/v2.2.1/packages/core/src/shell.ts#L264-L317)
- [OpenCode 2.2.1 session environment](https://github.com/anomalyco/opencode/blob/v2.2.1/packages/core/src/session/environment.ts)
- [Direnv execution and approval model](https://direnv.net/man/direnv.1.html)
- [Direnv 2.37.1 approval states](https://github.com/direnv/direnv/blob/v2.37.1/internal/cmd/rc.go)
- [Nix-direnv 3.1.2 cache, watches, and GC roots](https://github.com/nix-community/nix-direnv/blob/3.1.2/direnvrc)

See the [repository setup and verification procedure](../../human/cookbook/opencode-devshells.md).
