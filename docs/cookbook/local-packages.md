# Local packages

## Run a configured application

Run these commands from the checkout. They need Nix with flakes enabled.
They do not activate a user profile or switch the system.

```sh
nix run .#fastfetch
nix run .#starship -- print-config
nix shell .#yazi .#neovim -c yazi
nix build .#btop
```

Use `nix eval --json .#packages.x86_64-linux --apply builtins.attrNames`
to list the outputs for that system. The default btop, Starship and Yazi
packages use Catppuccin Mocha. Select the `-plain` variant to omit the theme.
Run only one variant of a program in a given profile.

Applications still have access to the files and credentials of the calling
user. Use a disposable account for an isolated test. A graphical client also
needs a compatible display session. A package cannot grant PAM access,
install a login shell or register a system service on a foreign machine.

Yazi uses packaged defaults for files missing from the user configuration.
Keep plugins and `init.lua` in the directory managed by `ya`. A user
`yazi.toml` or `theme.toml` replaces the corresponding packaged file.
The temporary view of both directories lasts for one Yazi process.

The direnv package loads nix-direnv before user libraries. It keeps
`DIRENV_CONFIG`, project approvals and strict mode under user control.
Test changes in a disposable home with `just check opencode-direnv`.

## Reuse a package

Add `inputs.nixfiles.url = "github:tenzyu/nixfiles";` to your flake and
pin the revision you intend to use. For unpublished changes use a local
`path:` input. With `inputs`, `pkgs` and `system` in scope, the same output
works in a development shell or either module system.

```nix
devShells.${system}.default = pkgs.mkShell {
  packages = [inputs.nixfiles.packages.${system}.neovim];
};
```

```nix
# NixOS
environment.systemPackages = [inputs.nixfiles.packages.${system}.fastfetch];
```

```nix
# Home Manager
home.packages = [inputs.nixfiles.packages.${system}.btop];
```

## Change a configured application

Edit the owning feature under [modules/features](../../modules/features/).
The [flake-parts integration](https://nix-community.github.io/nix-wrapper-modules/md/getting-started.html#flake-parts)
publishes `flake.wrappers` as packages and reusable wrapper modules.
For example, [btop](../../modules/features/cli/btop.nix) adds a theme to
the base module. Build and run the package before checking its host selection.
Keep settings, runtime tools and behavioral checks beside that declaration.
Export unchanged binaries directly from Nixpkgs.

The host selects packages, session hooks and services. Keep account-specific
values such as `NH_OS_FLAKE` in the session. Keep credentials and mutable
state outside the store. On hosts with ephemeral homes, check the owning
feature's Preservation claims before changing a state path.

## Maintain a package recipe

Local recipes are defined in `pkgs/NAME/package.nix` and exported as
flake packages using nixpkgs' packagesFromDirectoryRecursive.
The host overlay exposes the same derivations as `pkgs.NAME`. Host overrides
of dependencies do not change these packages.
Local packages use the shared nixos-unstable pin by default, so
libraries and subprocess tools share store paths with the system.
Host modules select packages and own services, permissions and
default handlers. Packages in this directory share a native Nixpkgs scope,
so a local package may name another local package as a callPackage input.
Every registered package automatically gets a `package-NAME` check from
its required `pkgs/NAME/test.nix` contract and the shared
[package check builder](../../tests/packages/default.nix); no independent
check manifest or host evaluation is needed. A missing test contract fails
the aggregate rather than silently omitting the package.
For a package that needs the patched CI import store, set `patched = true;`
in its test contract, as in [operator-rom](../../pkgs/operator-rom/test.nix).

Prefer nixpkgs when it contains the intended package. Otherwise
prefer official release binaries or a substitutable upstream flake
output. Use standard nixpkgs builders and hooks; keep build dependencies
out of binary-only packages. Source pins and hashes are committed.

Skwir uses its minimal release binary and a matching upstream Home
Manager module, imported as a non-flake input. Aviary uses the
official Linux release binary, repackaged against the same stable
runtime libraries as the other local applications. Do not enable
accept-flake-config or disable signature verification.

## Update on demand

Update flake inputs normally:

    just update

For a local package, use the pinned nix-update tool in the repository
root:

    nix shell --inputs-from . nixpkgs#nix-update -c \
      nix-update --flake --use-github-releases \
        --override-filename pkgs/zex/package.nix zex

Use the intended local package and its actual fetcher; cclip builds C/Meson source and generates ext-data-control-v1 bindings. Do not apply a release-binary updater indiscriminately.
Check the resulting version, hash and release artifact. If the updater
cannot prefetch a release-file hash in an isolated build environment,
use the new URL with nix store prefetch-file --json URL and enter the
returned SHA-256 SRI hash. Do not use that flat hash for a source-tree
fetcher such as fetchFromGitHub.

Skwir's release version is derived from its pinned source workspace.
Change its input tag in flake.nix and run:

    just update skwir

Then prefetch the matching upstream minimal release artifact with
`nix store prefetch-file --json URL` and update only the binary hash in
`pkgs/skwir/package.nix`. The source-tree lock and release-file hash
authenticate different artifacts; neither can replace the other.

Herdr ships the upstream static Linux release binary and the matching
source archive's integration assets and skill. Update both hashes for
its new tag; no Rust or Zig compilation is required.

Review and test the change before activation. For example:

    git diff
    just check package-zex
    just check host-policy

If nixpkgs later contains the intended application, verify runtime
behavior and integration before replacing the local package. Revert
the relevant Git commit and use the previous NixOS generation to
roll back. Application data is not changed by package updates.
