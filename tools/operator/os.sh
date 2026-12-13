# Local NixOS lifecycle adapter. Native Nix and NH own the actual state.
set -euo pipefail

usage() {
  echo 'Usage: bash tools/operator/os.sh {plan|build|switch|boot} [iets|nix]' >&2
  exit 2
}
die() { echo "$*" >&2; exit 1; }

(( $# >= 1 && $# <= 2 )) || usage
action=$1
evaluator=${2:-iets}
case "$action" in plan|build|switch|boot) ;; *) usage ;; esac
case "$evaluator" in iets|nix) ;; *) usage ;; esac

cd "$(dirname -- "${BASH_SOURCE[0]}")/../.."
host=$(hostname -s)
[[ $host =~ ^[a-zA-Z0-9_-]+$ ]] || die 'Invalid local hostname.'
target=".#nixosConfigurations.$host.config.system.build.toplevel"

flags=()
if [[ $evaluator == iets ]]; then
  command -v iets >/dev/null || die 'iets is unavailable; retry with the nix evaluator.'
  flags+=(--iets)
fi

if [[ $action == plan ]]; then
  exec bash tools/operator/remote-realise.sh --plan "${flags[@]}" "$target"
fi

[[ ! -e result || -L result ]] || die 'Refusing to replace a non-symlink result.'
if [[ $action != build ]]; then
  command -v nh >/dev/null || die 'NH is required for activation.'
fi

# Select the route before starting. Never fall back to another route after
# a failed build or transfer. Native distributed scheduling remains explicit.
remote=false
if grep -qvE '^[[:space:]]*(#|$)' /etc/nix/machines 2>/dev/null; then
  remote=true
else
  status=$?
  if (( status != 1 )) && [[ -e /etc/nix/machines || -L /etc/nix/machines ]]; then
    die 'Cannot inspect /etc/nix/machines.'
  fi
fi

echo "==> $host: $action ($evaluator)" >&2
if "$remote"; then
  out=$(bash tools/operator/remote-realise.sh "${flags[@]}" "$target")
elif [[ $evaluator == iets ]]; then
  out=$(iets build --builder daemon --timings --out-link result "$target")
else
  out=$(nix build --store daemon --no-update-lock-file --no-write-lock-file \
    --print-out-paths --out-link result "$target")
fi

# Never activate a stale result, a different host, or a non-system output.
[[ $out =~ ^/nix/store/[0-9a-z]{32}-nixos-system-$host-[^/[:space:]]+$ ]] ||
  die 'Build did not return exactly one local system output.'
[[ $(readlink -e result) == "$out" ]] || die 'Result link differs from build output.'
nix-store --store daemon --check-validity "$out"
[[ -x $out/bin/switch-to-configuration ]] || die 'Output has no system activation program.'
if [[ $action == build ]]; then
  printf '%s\n' "$out"
else
  # NH handles specialisations, elevation, test/boot phases and generation
  # bookkeeping using the exact realised store installable, not the flake.
  exec nh os "$action" "$out"
fi
