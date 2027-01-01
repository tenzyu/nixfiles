set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments
set working-directory := "../../.."

[private]
default:
    @just --list config

# List configured hosts.
hosts:
    @nix eval --json .#nixosConfigurations --apply builtins.attrNames | jq -r '.[]'

# Inspect the actual flake with the upstream Nix TUI (no activation).
inspect:
    @nix shell --inputs-from . nixpkgs#nix-inspect --command nix-inspect -p "$PWD"

# Read an evaluated NixOS value. Strings print without JSON quotes.
value host option:
    @nix eval --json ".#nixosConfigurations.$1.config.$2" | jq -r .

# Find the active definitions of a NixOS option.
origins host option:
    @nix eval --json ".#nixosConfigurations.$1.options.$2.definitionsWithLocations" --apply 'map (d: d.file)' | jq -r '.[]'

# Compare evaluated configurations at Git revisions or WORKTREE.
diff base="HEAD" target="WORKTREE":
    @nix run .#inspect-config -- diff-config "$@"

# Inspect or Hillclimb package layers using layers.toml (pass --next, --html OUT, --check).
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
