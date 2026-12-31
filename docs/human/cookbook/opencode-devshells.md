# Enable per-command development environments in OpenCode

The [OpenCode direnv feature](../../../modules/features/development/opencode-direnv.nix) loads an approved environment per shell command. The shared server keeps its own environment.

## Enable a repository

If the flake defines `devShells.<system>.default`, create `.envrc`:

```sh
nix_direnv_disallow_fallback
watch_file nix/*.nix
use flake . --no-write-lock-file
```

Omit the `watch_file` line if the project has no `nix/` directory. Add watches for any other files that determine the devShell. Add `.direnv/` to `.gitignore`. Track `.envrc` in Git.

Review `.envrc` before running `direnv allow` in its directory. Do not configure blanket approval for the home directory or automatically approve files from plugins. Approval permits `.envrc` to execute as your user. `use flake` permits the repository's shell hook to execute.

Once the NixOS user profile installs the plugin, OpenCode discovers `~/.config/opencode/plugins/direnv.ts` globally. Config reload does not require a server restart. Check `/api/plugin` for `nixfiles.direnv` at the target location.

Set the shell tool’s `workdir` to the project or a subdirectory. For a named shell use `nix develop .#browser-verification -c ...`. See [limits and sources](../../agent/memory/opencode-direnv-design.md#limits).

## Verify

```sh
just check opencode-direnv
just check rtk-rewrites
```

Verify the installed plugin with a shell invocation through OpenCode’s API. Check the working directory and a nonsecret variable from the project. [RTK hook verification](t3code-neko7.md#codex-rtk-hook)

To disable the integration, set `local.users.tenzyu.features.opencode-direnv.enable = false` and switch the NixOS configuration. Project `.envrc` files and nix-direnv caches remain on disk.
