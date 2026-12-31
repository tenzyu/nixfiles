# Keep credentials out of command arguments, tracing, and persistent Nix config.
set +x
set -euo pipefail

if ! command -v gh >/dev/null; then
  echo 'GitHub CLI (gh) is required for authenticated flake updates.' >&2
  exit 1
fi
if ! token=$(gh auth token --hostname github.com 2>/dev/null) || [[ ! $token =~ ^[A-Za-z0-9_]+$ ]]; then
  echo 'GitHub authentication is unavailable. Run: gh auth login --hostname github.com' >&2
  exit 1
fi

# Preserve the caller's Nix configuration and already-configured credentials.
# Nix gives an existing map entry precedence over an extra-access-tokens entry.
NIX_CONFIG="${NIX_CONFIG:+$NIX_CONFIG$'\n'}extra-access-tokens = github.com=$token" \
  exec nix flake update "$@"
