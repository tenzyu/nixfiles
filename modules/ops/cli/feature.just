set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments
set working-directory := "../../.."

[private]
default:
    @just --list feature

inspect_config := "nix run .#inspect-config --"

# Search across host, user, scope, feature; jump to local definitions.
browse:
    @nix run --no-update-lock-file .#feature-browser

# Read evaluated feature data or the origins of a selection.
data path="features":
    @nix eval --no-update-lock-file --json ".#featureInventory.$1"

# Show feature selections, registrations, checks, claims and reference candidates.
impact name:
    @{{inspect_config}} impact "$@"

# Explore all checkout files or trace a feature to definitions, inputs and state.
graph name="":
    #!/usr/bin/env bash
    set -euo pipefail
    tool=$(just realise feature-graph)
    file=$({{inspect_config}} graph "${1:-}")
    "$tool/bin/graphify" export html --graph "$file" >&2
    test -s "${file%.json}.html"
    echo "${file%.json}.html"

# Audit the layers and cycles of a JSON graph from just feature graph.
audit file:
    @tool=$(just realise feature-graph); "$tool/bin/python3" -B modules/ops/inspection/audit_graph.py "$1"

# Report references and storage claims before or after retirement. Never delete.
retire feature base="":
    @{{inspect_config}} retire "$@"
