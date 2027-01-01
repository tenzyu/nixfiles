set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments

[private]
default:
    @just --list

# List the full tree, a module or one recipe. Try just help t3 update.
help *path:
    @for name in "$@"; do [[ -n $name && $name != -* ]] || exit 2; done
    @if (( $# )); then just --show "$@" 2>/dev/null || just --usage "$@"; \
    else just --list --list-submodules; fi

# Show the revision under review and any local edits.
[group('Inspection')]
revision:
    @git rev-parse HEAD
    @git status --short

# Refresh flake inputs and any stale theme snapshots. Omit inputs for all. Activation is separate.
[group('System')]
update *inputs:
    @for input in "$@"; do [[ -n $input && $input != -* && $input != *[[:space:]]* ]] || exit 2; done
    @bash modules/ops/system/update.sh "$@"
    @bash modules/features/catppuccin/_catppuccin/refresh.sh

# Inspect the evaluated derivation/output; does not activate.
[group('System')]
plan evaluator="iets" *args:
    @bash modules/ops/system/os.sh plan "$@"

# Build the local NixOS system without activation.
[group('System')]
build evaluator="iets" *args:
    @bash modules/ops/system/os.sh build "$@"

# Build and register the next boot generation without live activation.
[group('System')]
boot evaluator="iets" *args:
    @bash modules/ops/system/os.sh boot "$@"

# Activate the local host. Use --profile for timings, --impure for local inputs or --rollback HOST GENERATION to recover.
[group('System')]
switch *args:
    @bash modules/ops/system/os.sh switch "$@"

# Build a flake output without activation or a result link. Print its store path.
[group('System')]
realise output:
    @nix build --no-update-lock-file --no-write-lock-file --no-link --print-out-paths ".#$1"

[private]
_git-flake:
    @files=$(git ls-files --others --exclude-standard); \
    if [[ -n "$files" ]]; then \
        printf 'Git flakes exclude untracked files. Review and stage intended inputs:\n%s\n' "$files" >&2; \
        exit 1; \
    fi

# Build validation or a named check. Add verbose for full logs.
[group('Checks')]
check name="validation" logs="short": _git-flake
    @case "$2" in short) flags=() ;; verbose) flags=(-L) ;; *) exit 2 ;; esac; \
    status=0; \
    nix build "${flags[@]}" --keep-going --no-link --print-out-paths --option allow-import-from-derivation false ".#checks.x86_64-linux.$1" || status=$?; \
    if [[ $status != 0 && $2 == short ]]; then \
        nix log ".#checks.x86_64-linux.$1" | tail -n 40 >&2 || true; \
    fi; \
    exit "$status"

# Evaluate individual checks with the installed iets client in a bounded scope.
[group('Checks')]
eval-checks: _git-flake
    @systemd-run --user --scope -q -p MemoryHigh=13G -p MemoryMax=15G -p MemorySwapMax=0 bash modules/ops/ci-selection/eval-checks.sh

# Show live evaluated cross-layer contracts (compute, kernelTarget, and local.ai.*).
[group('Inspection')]
contracts:
    @nix eval --no-update-lock-file --json .#debug --apply 'd: let f = d.config.flake; in { kernelTarget = d.config.local.kernelTarget; compute = { inherit (d.config.local.compute) host identity; endpoints = builtins.mapAttrs (_: e: e.url) d.config.local.compute.network.endpoints; }; ai = builtins.mapAttrs (_: h: builtins.mapAttrs (_: p: { inherit (p.local.ai) capabilities; proxies = builtins.mapAttrs (_: x: { inherit (x) unitName url apiFamily upstreamUrl; }) p.local.ai.proxies; clients = builtins.mapAttrs (_: c: { inherit (c) enable guidePath; }) p.local.ai.clients; }) h.config.local.profiles) f.nixosConfigurations; }' | jq .

# Build, measure and verify the neko5 kernel. Run `just kernel` for help.
[group('System')]
mod kernel 'modules/ops/kernel/justfile'

# Inspect roots, generations and closures. Cleanup requires confirmation.
[group('Store')]
mod store 'modules/ops/cli/store.just'

# Inspect neko5 memory, wakeups, Jay, sockets and portals.
[group('Diagnostics')]
mod desktop 'modules/ops/cli/desktop.just'

# Inspect cache delivery and enroll a verified key.
[group('Compute')]
mod cache 'modules/ops/cli/cache.just'

# Manage ephemeral instances on the restricted Incus remote.
[group('Compute')]
mod lab 'modules/ops/cli/lab.just'

# Advance or roll back the locked T3 user generation on neko7 from a separate SSH session.
[group('Releases')]
mod t3 'modules/ops/cli/t3.just'

# Manage the independent agent-harness selection and manager.
[group('Releases')]
mod harness 'modules/ops/cli/harness.just'

# Manage the gated production profile on neko7. Activation stays manual.
[group('Releases')]
mod splitcast 'modules/ops/cli/splitcast.just'

# Operate the guarded Minecraft container on neko7.
[group('Releases')]
mod minecraft 'modules/ops/cli/minecraft.just'

# Provision and inspect the private neko7 MCP endpoint.
[group('Compute')]
mod mcp 'modules/ops/cli/mcp.just'


# Plan or build a remote installable and import its closure.
[group('System')]
mod remote 'modules/ops/cli/remote.just'

# Inspect validation, test CI selection or run the full flake.
[group('Checks')]
mod checks 'modules/ops/cli/checks.just'

# Inspect evaluated host settings, definitions and differences.
[group('Inspection')]
mod config 'modules/ops/cli/config.just'

# List profile packages or run one by key. Try just configured list neko7 tenzyu.
[group('Inspection')]
mod configured 'modules/ops/cli/configured.just'

# Browse features, trace declarations and review retirement.
[group('Inspection')]
mod feature 'modules/ops/cli/feature.just'

# List buildable images and inspect local guests and services.
[group('Compute')]
mod compute 'modules/ops/cli/compute.just'

# Review retained state and confirm removal of an unclaimed path.
[group('Store')]
mod persist 'modules/ops/cli/persist.just'

# Inspect failed services and boot warnings.
[group('Diagnostics')]
mod diagnostics 'modules/ops/cli/diagnostics.just'
