set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments

inspect_config := "nix run .#inspect-config --"

[private]
default:
    @just --list

# List all operations or inspect one signature, e.g. just help t3 update.
help *recipe:
    @for name in "$@"; do [[ -n $name && $name != -* ]] || exit 2; done
    @if (( $# )); then just --show "$@"; else just --list --list-submodules; fi

# Update flake.lock using the existing GitHub CLI login; optionally select inputs.
[group('System')]
update *inputs:
    @for input in "$@"; do [[ -n $input && $input != -* && $input != *[[:space:]]* ]] || exit 2; done
    @bash modules/ops/system/update.sh "$@"

# Build the local NixOS system without activation.
[group('System')]
build evaluator="iets" *args:
    @bash modules/ops/system/os.sh build "$@"

# Switch to the built system. Add --impure for local inputs or --profile for timings.
[group('System')]
switch *args:
    @bash modules/ops/system/os.sh switch "$@"

# Build and register the next boot generation without live activation.
[group('System')]
boot evaluator="iets" *args:
    @bash modules/ops/system/os.sh boot "$@"

# Inspect the evaluated derivation/output; does not activate.
[group('System')]
plan evaluator="iets" *args:
    @bash modules/ops/system/os.sh plan "$@"

# List buildable guest images without building or deploying them.
[group('Compute')]
images:
    @nix eval --json .#checks.x86_64-linux.workload-images.workloads | jq -r '.[].name'

# A read-only view of native managers, no persisted inventory.
[group('Compute')]
status:
    @sudo incus list local: --all-projects
    @systemctl list-units 'container@*.service' --all --no-pager
    @systemctl --user list-units --type=service --state=running,failed --no-pager
    @systemctl --failed --no-pager
    @free -h
    @df -h / /nix/store

# Build a flake output without activation or a result link. Print its store path.
[group('System')]
realise output:
    @nix build --no-link --print-out-paths ".#$1"

[private]
_git-flake:
    @files=$(git ls-files --others --exclude-standard); \
    if [[ -n "$files" ]]; then \
        printf 'Git flakes exclude untracked files. Review and stage intended inputs:\n%s\n' "$files" >&2; \
        exit 1; \
    fi

# Run validation or a named check, including a framework suite.
[group('Checks')]
check name="validation": _git-flake
    @status=0; \
    nix build --keep-going --no-link --print-out-paths --option allow-import-from-derivation false ".#checks.x86_64-linux.$1" || status=$?; \
    if [[ "$status" -ne 0 ]]; then \
        nix log ".#checks.x86_64-linux.$1" | tail -n 40 >&2 || true; \
        exit "$status"; \
    fi

# Run validation or a named check with full build logs.
[group('Checks')]
check-verbose name="validation": _git-flake
    @nix build -L --keep-going --no-link --print-out-paths --option allow-import-from-derivation false ".#checks.x86_64-linux.$1"

# Evaluate individual checks with the installed iets client in a bounded scope.
[group('Checks')]
eval-checks: _git-flake
    @systemd-run --user --scope -q -p MemoryHigh=13G -p MemoryMax=15G -p MemorySwapMax=0 bash modules/ops/ci-selection/eval-checks.sh

# Run all flake checks, including integration tests.
[group('Checks')]
check-all: _git-flake
    @nix flake check -L --keep-going

# Show public tier placement, signed cache profiles and discovered workloads.
[group('Checks')]
relay-manifest: _git-flake
    @nix eval --json --option allow-import-from-derivation false .#checks.x86_64-linux.validation.relayManifest | jq .

# Test CI selection against disposable merge commits and push ranges.
[group('Checks')]
check-ci:
    @python3 -B modules/ops/ci-selection/test_plan.py

# Show the revision under review and any local edits.
[group('Inspection')]
revision:
    @git rev-parse HEAD
    @git status --short

# List configured hosts.
[group('Inspection')]
hosts:
    @nix eval --json .#nixosConfigurations --apply builtins.attrNames | jq -r '.[]'

# Show live evaluated cross-layer contracts (compute, kernelTarget, and local.ai.*).
[group('Inspection')]
contracts:
    @nix eval --no-update-lock-file --json .#debug --apply 'd: let f = d.config.flake; in { kernelTarget = d.config.local.kernelTarget; compute = { inherit (d.config.local.compute) host identity; endpoints = builtins.mapAttrs (_: e: e.url) d.config.local.compute.network.endpoints; }; ai = builtins.mapAttrs (_: h: builtins.mapAttrs (_: p: { inherit (p.local.ai) capabilities; proxies = builtins.mapAttrs (_: x: { inherit (x) unitName url apiFamily upstreamUrl; }) p.local.ai.proxies; clients = builtins.mapAttrs (_: c: { inherit (c) enable guidePath; }) p.local.ai.clients; }) h.config.local.profiles) f.nixosConfigurations; }' | jq .

# Inspect or Hillclimb package layers using layers.toml (pass --next, --html OUT, --check).
[group('Inspection')]
layers *args:
    #!/usr/bin/env bash
    set -euo pipefail
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    graphify-index >/dev/null 2>&1 || true
    gfile=$(python3 -c 'import pathlib; c=sorted(pathlib.Path.home().joinpath(".cache/graphify").glob("*/graph.json"), key=lambda p: p.stat().st_mtime, reverse=True); print(c[0] if c else "")')
    harness layers nix-edges --root . -o "$tmp/nix-edges.json"
    if [[ -n "$gfile" ]]; then
      harness layers --graph "$gfile" --extra-edges "$tmp/nix-edges.json" --layers layers.toml "$@"
    else
      harness layers --extra-edges "$tmp/nix-edges.json" --layers layers.toml "$@"
    fi

# Read an evaluated NixOS value. Strings print without JSON quotes.
[group('Inspection')]
value host option:
    @nix eval --json ".#nixosConfigurations.$1.config.$2" | jq -r .

# Find the active definitions of a NixOS option.
[group('Inspection')]
origins host option:
    @nix eval --json ".#nixosConfigurations.$1.options.$2.definitionsWithLocations" --apply 'map (d: d.file)' | jq -r '.[]'

# Read evaluated feature data or the origins of a selection.
[group('LLM & code review')]
feature-data path="features":
    @nix eval --no-update-lock-file --json ".#featureInventory.$1"

# Show feature selections, registrations, checks, claims and reference candidates.
[group('LLM & code review')]
impact feature:
    @{{inspect_config}} impact "$@"

# Explore all checkout files or trace a feature to definitions, inputs and state.
[group('LLM & code review')]
graph feature="":
    #!/usr/bin/env bash
    set -euo pipefail
    tool=$(nix build --no-link --print-out-paths .#feature-graph)
    file=$({{inspect_config}} graph "${1:-}")
    "$tool/bin/graphify" export html --graph "$file" >&2
    test -s "${file%.json}.html"
    echo "${file%.json}.html"

# Audit the layers and cycles of a JSON graph from just graph.
[group('LLM & code review')]
audit-graph file:
    @tool=$(just realise feature-graph); "$tool/bin/python3" -B modules/ops/inspection/audit_graph.py "$1"

# Refresh locked Catppuccin snapshots after updating its pin. Review before staging.
[group('System')]
refresh-theme:
    @bash modules/features/catppuccin/_catppuccin/refresh.sh

# Compare evaluated configurations at Git revisions or WORKTREE.
[group('LLM & code review')]
diff-config base="HEAD" target="WORKTREE":
    @{{inspect_config}} diff-config "$@"

# Report references and storage claims before or after retirement. Never delete.
[group('LLM & code review')]
retire feature base="":
    @{{inspect_config}} retire "$@"

# Resolve one installable without building or importing it.
[group('System')]
remote-plan installable output="out":
    @bash modules/ops/system/remote-realise.sh --plan "$1" "$2"

# Build, measure and verify the neko5 kernel. Run `just kernel` for help.
[group('System')]
mod kernel 'modules/ops/kernel/justfile'

# Search across host, user, scope, feature; jump to local definitions.
[group('Inspection')]
features:
    @nix run --no-update-lock-file .#feature-browser

# Inspect the actual flake with the upstream Nix TUI (no activation).
[group('Inspection')]
inspect:
    nix shell --inputs-from . nixpkgs#nix-inspect --command nix-inspect -p "$PWD"

# Inspect focused/deferred check membership from the actual Nix check graph.
[group('Checks')]
validation-plan: _git-flake
    nix eval --json .#checks.x86_64-linux.validation.plan | jq .

# Whole-DAG remote realisation with cache-first runtime import (no activation).
[group('System')]
remote-realise installable output="out":
    bash modules/ops/system/remote-realise.sh "$1" "$2"

# Show system state owners, retained generations and unclaimed disk usage.
[group('Store')]
persist:
    @sudo /run/current-system/sw/bin/persist

# Remove one unclaimed /persist path after an interactive confirmation.
[group('Store')]
persist-clean path:
    @[[ $1 == /persist/* && $1 != /persist/ && /$1/ != */../* ]]
    @sudo /run/current-system/sw/bin/persist --remove "$1"

# Local system or user service failures; native pager and permissions.
[group('Diagnostics')]
failed-services scope="system":
    @case "$1" in system|user) systemctl "--$1" --failed ;; *) exit 2 ;; esac

# Current boot warnings, using native journal pagination.
[group('Diagnostics')]
journal:
    journalctl -b -p warning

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

# Inspect or change the neko7 T3 user generation. Use an independent SSH session.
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
