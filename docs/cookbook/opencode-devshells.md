# Enable per-command development environments in OpenCode

[Module](../../modules/50-features/development/opencode-direnv.nix) · [Plugin](../../assets/opencode/direnv.ts)

The `opencode-direnv` Home Manager feature loads an approved direnv environment into each OpenCode shell invocation. It does not start the shared server inside a project's devShell or change `process.env`.

## Execution path

See the [OpenCode direnv execution path](opencode-direnv-design.md#execution-path).

## Cache and garbage collection

See the [cache and garbage collection behavior](opencode-direnv-design.md#cache-and-garbage-collection).

## Enable a repository

If the flake defines `devShells.<system>.default`, create `.envrc`:

```sh
nix_direnv_disallow_fallback
watch_file nix/*.nix
use flake . --no-write-lock-file
```

Omit the `watch_file` line if the project has no `nix/` directory. Add watches for any other files that determine the devShell. Add `.direnv/` to `.gitignore`. Track `.envrc` in Git.

Review `.envrc` before running `direnv allow` in its directory. Do not configure blanket approval for the home directory or automatically approve files from plugins. Approval permits `.envrc` to execute as your user. `use flake` permits the repository's shell hook to execute.

After Home Manager activation, OpenCode discovers `~/.config/opencode/plugins/direnv.ts` globally. Config reload does not require a server restart. Check `/api/plugin` for `nixfiles.direnv` at the target location.

Run commands normally with the shell tool's `workdir` set to the repository or a subdirectory. This also works for other repositories with approved `.envrc` files. Select named shells explicitly. Use `nix develop .#browser-verification -c ...` when a task needs a different shell from the repository's default.

## Limits

Read the [direnv integration limits](opencode-direnv-design.md#limits).

## Verify

```sh
nix build .#checks.x86_64-linux.opencode-direnv
nix build .#checks.x86_64-linux.rtk-rewrites
```

The direnv tests use real subprocesses and isolated temporary homes. They cover concurrent repositories, unset values, subdirectories, edited scripts, denied scripts, and failed scripts. To verify the actual child environment, test the installed plugin through OpenCode's shell API.

RTK is enabled separately. The `rtk` feature generates `~/.config/rtk/config.toml` with the current Biome and project lint exclusions and an explicit telemetry refusal. `rtk-rewrites` proves those commands remain native while `git status` still uses RTK, and covers read-only global initialization and the Codex PreToolUse hook. See [the Codex RTK hook](t3code-neko7.md#codex-rtk-hook) and [the upstream correctness report](https://github.com/rtk-ai/rtk/issues/3117).

To disable the integration, set `local.users.tenzyu.features.opencode-direnv.enable = false` and switch the NixOS configuration. Project `.envrc` files and nix-direnv caches remain on disk.

## Sources

See the [integration source references](opencode-direnv-design.md#sources).
