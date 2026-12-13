# Local packages

Local packages are defined in pkgs/NAME/package.nix and exported as
flake packages using nixpkgs' packagesFromDirectoryRecursive.
The host overlay exposes the same derivations as pkgs.NAME;
Local packages use the host's stable nixpkgs pin by default, so
libraries and subprocess tools share store paths with the system.
Host modules select packages and own services, permissions and
default handlers. Package checks live in tests/packages and do not
evaluate a host.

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

    nix shell --inputs-from . nixpkgs-unstable#nix-update -c \
      nix-update --flake --use-github-releases \
        --override-filename pkgs/zex/package.nix zex

Use the intended local package and its actual fetcher; cclip builds C/Meson source and generates ext-data-control-v1 bindings. Do not apply a release-binary updater indiscriminately.
Check the resulting version, hash and release artifact. If the updater
cannot prefetch a release-file hash in an isolated build environment,
use the new URL with nix store prefetch-file --json URL and enter the
returned SHA-256 SRI hash. Do not use that flat hash for a source-tree
fetcher such as fetchFromGitHub.

Skwir needs both pins to move together: update its binary package with
the same nix-update command, change the skwir input's tag in flake.nix
to the same release, then run:

    just update skwir

Updating a fixed tag in flake.lock alone does not select a newer tag.

Herdr ships the upstream static Linux release binary and the matching
source archive's integration assets and skill. Update both hashes for
its new tag; no Rust or Zig compilation is required.

Review and test the change before activation. For example:

    git diff
    nix build --no-link .#checks.x86_64-linux.package-zex
    nix build --no-link .#checks.x86_64-linux.host-policy

The normal validation workflow runs the package and host checks.
There is no scheduled updater, version registry or update bot.

If nixpkgs later contains the intended application, verify runtime
behavior and integration before replacing the local package. Revert
the relevant Git commit and use the previous NixOS generation to
roll back. Application data is not changed by package updates.
