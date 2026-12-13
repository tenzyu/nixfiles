# Local NixOS lifecycle adapter. Native Nix and NH own the actual state.
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/phase.sh"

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
  timing_flags=()
  if [[ ${NIXFILES_VERBOSE:-0} == 1 ]]; then timing_flags+=(--timings); fi
  out=$(phase_run "local-realisation (iets)" iets build --builder daemon --log-format bar "${timing_flags[@]}" --out-link result "$target")
else
  out=$(phase_run "local-realisation (nix)" nix build --store daemon --log-format bar --no-update-lock-file --no-write-lock-file \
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
  # Explicit confirmation/elevation overrides retain native output. Default sudo
  # uses the controlling terminal; the activation filter does not read stdin or
  # clear terminal lines. A terminal alone is not a reason to disable it.
  if [[ ${NIXFILES_VERBOSE:-0} == 1 || -n ${NH_ASK:-} || -n ${NH_ELEVATION_STRATEGY:-} ]]; then
    exec nh os "$action" "$out"
  fi

  echo "==> activation ($action) ..." >&2
  # Filter only known successful activation chatter, not arbitrary stderr.
  # Preserve the complete transcript on failure and never retry activation.
  log=$(mktemp)
  trap 'rm -f -- "$log"' EXIT
  if nh os "$action" "$out" 2>&1 | tee "$log" | awk '
    /^Starting \[systemd-run\] \/nix\/store\/[a-z0-9]{32}-[^[:space:]]+\/bin\/switch-to-configuration (test|boot)\.\.\.$/ { next }
    /^Started \[systemd-run\] \/nix\/store\/[a-z0-9]{32}-[^[:space:]]+\/bin\/switch-to-configuration (test|boot)\.$/ { next }
    /^Checking switch inhibitors\.\.\. done$/ { next }
    /^Not checking switch inhibitors \(action = boot\)$/ { next }
    /^(switching to|finished switching to) system configuration \/nix\/store\/[a-z0-9]{32}-[^[:space:]]+$/ { next }
    /^activating the configuration\.\.\.$/ { next }
    /^setting up \/etc\.\.\.$/ { next }
    /^reloading user units for [a-zA-Z0-9_-]+\.\.\.$/ { next }
    /^restarting sysinit-reactivation\.target$/ { next }
    /^Skipping "\/boot\/EFI\/(systemd\/systemd-bootx64\.efi|BOOT\/BOOTX64\.EFI)", same boot loader version in place already\.$/ { next }
    /^nixos-rebuild-switch-to-configuration\.service: Deactivated successfully\.$/ { next }
    /^nixos-rebuild-switch-to-configuration\.service: Consumed [0-9.]+(us|ms|s|min|h).* wall clock time.*\.$/ { next }
    { print; fflush() }
  '; then
    printf '==> %s: %s complete\n' "$host" "$action" >&2
  else
    status=$?
    echo 'Activation or output handling failed. Full NH transcript:' >&2
    cat "$log" >&2
    exit "$status"
  fi
fi
