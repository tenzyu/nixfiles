set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments
set working-directory := "../../.."

[private]
default:
    @just --list checks

[private]
_git-flake:
    @just _git-flake

# Inspect focused/deferred check membership from the actual Nix check graph.
plan: _git-flake
    @nix eval --json .#checks.x86_64-linux.validation.plan | jq .

# Show public tier placement, signed cache profiles and discovered workloads.
manifest: _git-flake
    @nix eval --json --no-update-lock-file --option allow-import-from-derivation false .#checks.x86_64-linux.validation.relayManifest

# Test CI selection against disposable merge commits and push ranges.
ci:
    @python3 -B modules/ops/ci-selection/test_plan.py

# Run all flake checks, including integration tests.
all: _git-flake
    @nix flake check -L --keep-going
