# Maintain configured applications and local packages

## Change a configured application

Keep settings, tools and behavior tests beside the [feature](../../../modules/features/). Export unchanged binaries from Nixpkgs. For custom settings use [flake.wrappers](https://nix-community.github.io/nix-wrapper-modules/md/getting-started.html#flake-parts) as in [btop](../../../modules/features/cli/btop.nix). Build and run the package before checking host selection.

Hosts select hooks and services. Keep `NH_OS_FLAKE` in the session, credentials and mutable state outside the store. Check Preservation before changing ephemeral HOME paths.

## Maintain a package recipe

Wrap the derivation in `pkgs/NAME/package.nix` with `withPackageTest "NAME" ./test.nix`. The [shared contract](../../../tests/packages/default.nix) runs through `passthru.tests.nixfiles`.
Run `just check package-NAME`. Use `patched = true;` for the CI import store, as in [operator-rom](../../../pkgs/operator-rom/test.nix).

Host overrides do not affect these derivations. Use `callPackage` for sibling dependencies. Hosts own permissions and handlers.

Prefer pinned `llm-agents` where available, then nixpkgs and official releases. Verify integration and signed cache availability. Commit pins and hashes. Keep compilers out of binary packages. Never enable `accept-flake-config` or disable signature checks.

## Update on demand

Update flake inputs with `just update`.

For a local package, use the pinned nix-update tool in the repository
root.

    nix shell --inputs-from . nixpkgs#nix-update -c \
      nix-update --flake --use-github-releases \
        --override-filename pkgs/zex/package.nix zex

Match the fetcher. cclip builds from source. Verify the artifact, version and hash. For a release file that cannot be prefetched during an isolated build, use the SHA-256 SRI from `nix store prefetch-file --json URL`. That flat hash cannot authenticate a tree fetched by `fetchFromGitHub`.

For Skwir, update the input tag in `flake.nix`, run `just update skwir` and prefetch the matching `skwir-base` deb. Change only the binary hash in `pkgs/skwir/package.nix`. Keep the upstream Home Manager module in sync.

Herdr ships the upstream static Linux release binary and the matching
source archive's integration assets and skill. Update both hashes for
its new tag; no Rust or Zig compilation is required.

Review and test the change before activation. For zex, run these checks.

    git diff
    just check package-zex
    just check host-policy

If nixpkgs later contains the intended application, verify runtime
behavior and integration before replacing the local package. Revert
the relevant Git commit and use the previous NixOS generation to
roll back. Application data is not changed by package updates.
