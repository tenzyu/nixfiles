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
    harness layers nix-edges --root . -o "$tmp/nix-edges.json"
    if graphify-index --cached-only > "$tmp/graph.json" 2>/dev/null &&
       jq -se 'length == 1 and (.[0] |
         (.nodes | type == "array") and (.links | type == "array")
       )' "$tmp/graph.json" >/dev/null 2>&1; then
      set -- --graph "$tmp/graph.json" "$@"
    else
      for arg in "$@"; do
        if [[ $arg == --check ]]; then
          echo 'Layer checks require a fresh graph. Run graphify-index in this checkout and retry.' >&2
          exit 1
        fi
      done
      echo 'Fresh Graphify graph unavailable. Reporting Nix edges only.' >&2
    fi
    harness layers --extra-edges "$tmp/nix-edges.json" --layers layers.toml "$@"
