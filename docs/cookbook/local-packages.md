# Local package lifecycle

A package is independent of its host. Keep the upstream artifact, build
contract, integration policy, update policy and activation distinct.

## Ownership and selection

1. Prefer a verified matching nixpkgs package.
2. Prefer official flake outputs and native modules if available. Keep
   their tested dependency pins; do not use follows merely to reduce
   lockfile size when it changes the upstream derivation or cache hit.
3. Otherwise use an independent pkgs/NAME/package.nix with callPackage,
   finalAttrs, the appropriate nixpkgs fetcher/builder and fixed hashes.
   fetchurl pins release bytes; fetchFromGitHub pins source trees.
   Standard unpacking, autoPatchelfHook, runtimeDependencies and
   copyDesktopItems own their respective concerns. Do not create a
   universal application builder. PATH wrappers are for subprocess tools;
   do not leak a foreign LD_LIBRARY_PATH into child processes.
4. Home Manager/NixOS features select packages and own permissions,
   default handlers, services and user configuration. A thin integration
   output may filter desktop registration without recompiling upstream.
   Never enable an unreviewed portal, MIME handler or daemon just by
   installing a package.

The flake exports the package set through packages.x86_64-linux. Local
definitions are discovered using nixpkgs' packagesFromDirectoryRecursive.
For example:

    nix build .#zex
    nix run .#tty7
    nix build .#checks.x86_64-linux.package-zex

The explicit source contracts are in
[scripts/ci/package-sources.json](../../scripts/ci/package-sources.json).
Every local package directory must appear in that policy. Its version
and hash live only in the package definition or flake lock.

## Build and cache identity

Skwir's official minimal package uses a shared Cargo.lock and
importCargoLock: dependency fetch/unpack derivations can be shared across
packages, but the whole workspace vendor closure must be realized on a
cold build. Minimal selects fewer compilation targets, not a smaller
lockfile. This is a build-time cost, not a runtime footprint. Changing
to fetchCargoVendor alone would group fetching but would not eliminate
the workspace dependency graph. Do not fork the lockfile/toolchain to
reduce an isolated benchmark.

Use upstream substitution when it exists. Aviary's cache URL and key
are explicitly declared in its feature and consumed by CI; never accept
arbitrary flake nixConfig. Both Aviary and Skwir retain their exact
upstream derivations underneath integration packages. Skwir has no
public binary cache confirmed. CI retains its runtime closure in the
GitHub Actions cache keyed by upstream derivation; only trusted
non-PR jobs save that cache. It is ephemeral, not a signed public
substituter. On the hosts, the existing distributed builder handles
unsubstitutable work; a first source build or a cache eviction can
still require compiling. Publishing a signed shared cache to hosts
would require a separately reviewed signing key and distribution
policy; do not disable signature checking or reuse unrelated keys.

## Update automation

[Local package updates](../../.github/workflows/update-packages.yml)
runs at 04:17 UTC daily on main and can also be run manually. Monday
and manual runs also check the current nixpkgs-unstable package set
and file a deduplicated migration-review issue for matching attribute
names. These are candidates, not evidence of identity or feature parity.

Discovery reads GitHub stable releases, rejects older versions,
prereleases, malformed tags and missing/mismatched release assets.
An existing PR for the exact version is not rebuilt or reopened.
No change means no package build. Each changed package independently
uses nix-update from the pinned nixpkgs, or updates only its explicitly
tagged flake input; unrelated lock graph changes are rejected.
For release files, use nix-update for the version edit and Nix's
store prefetch-file for the flat SHA-256. This avoids an intentional
failed fixed-output build just to discover a hash. Compare it to the
GitHub asset digest when supplied. Source-tree fetchers keep their
recursive hash semantics and use nix-update's standard source update. This authenticates no publisher signature:
reviewed upstream identity and the fixed content hash still matter.

The validation job has read-only permissions and checks the exact
updated package, selected host policy and applicable clipboard
regressions. A separate write-enabled job receives only a validated
patch, checks its allowed paths and base SHA, and creates one PR
against main. It does not execute the changed code. A failed build or
stale base cannot publish an update. The workflow never force-pushes,
merges, activates a host, or changes live application data.

Local discovery and regression tests:

    python3 scripts/ci/package_updates.py plan --check-nixpkgs
    python3 -m unittest discover -s scripts/ci -p test_package_updates.py -v
    nix build .#checks.x86_64-linux.package-updater

For a manual version update in a clean checkout, use the discovered
target object from plan with the apply subcommand; then build its
package check and host-policy before opening a PR. Existing legacy
host-coupled fetches (AndroidMic, Parsec's mutable download URL,
Waydroid script) and manually installed Phoenix are not automatically
rewritten by this updater. Their source/ownership contract must be
migrated deliberately rather than inferring a version from a mutable
URL. Existing unrelated root flake inputs are unchanged.

GitHub Actions must allow its token to create pull requests and issues;
if the repository/org policy disallows this, the validation still
runs but publishing fails visibly. No new permanent token is required.
The normal Actions PR trigger may require human approval for
GITHUB_TOKEN-created PRs, so the update job validates before publication.

## Retirement and rollback

When a migration candidate appears, verify the exact upstream, version,
runtime and integration contracts. Switch the consumer to the reviewed
nixpkgs or official flake output and remove the retired local definition
and source policy together. Pin rollback is a Git revert followed by a
reviewed host generation switch; no data or secret removal is automatic.
