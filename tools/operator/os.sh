# Local NixOS lifecycle adapter. Native Nix and NH own the actual state.
set -euo pipefail
trap 'exit 130' INT
trap 'exit 143' TERM
source "$(dirname -- "${BASH_SOURCE[0]}")/phase.sh"

usage() {
  echo 'Usage: bash tools/operator/os.sh {plan|build|switch|boot} [iets|nix] [--profile (switch only)]' >&2
  exit 2
}
die() { echo "$*" >&2; exit 1; }

(( $# >= 1 )) || usage
action=$1
shift
case "$action" in plan|build|switch|boot) ;; *) usage ;; esac
evaluator=
profile=false
for arg in "$@"; do
  case "$arg" in
    iets|nix) [[ -z $evaluator ]] || usage; evaluator=$arg ;;
    --profile) [[ $action == switch && $profile == false ]] || usage; profile=true ;;
    *) usage ;;
  esac
done
evaluator=${evaluator:-iets}
if "$profile"; then
  command -v python3 >/dev/null || die 'Profiling requires python3.'
  exec python3 "$(dirname -- "${BASH_SOURCE[0]}")/switch_profile.py" "${BASH_SOURCE[0]}" "$action" "$evaluator"
fi

cd "$(dirname -- "${BASH_SOURCE[0]}")/../.."
host=$(hostname -s)
[[ $host =~ ^[a-zA-Z0-9_-]+$ ]] || die 'Invalid local hostname.'
target=".#nixosConfigurations.$host.config.system.build.toplevel"

flags=()
if [[ $evaluator == iets ]]; then
  command -v iets >/dev/null || die 'iets is unavailable; retry with the nix evaluator.'
  flags+=(--iets)
fi

if [[ $action != plan && -z ${NIXFILES_UI_FD:-} && -t 2 && ${TERM:-dumb} != dumb &&
      ${NIXFILES_VERBOSE:-0} != 1 && -z ${NH_ASK:-} && -z ${NH_ELEVATION_STRATEGY:-} &&
      -z ${NH_ELEVATION_PROGRAM:-} && -z ${NH_SUDO_ASKPASS:-} &&
      -z ${NH_SUDOOPTS:-} && -z ${NIX_SUDOOPTS:-} ]] && command -v python3 >/dev/null; then
  if ! command -v nixfiles-rom >/dev/null; then
    [[ ${NIXFILES_ROM_BOOTSTRAP:-0} != 1 ]] || die 'Build monitor unavailable; use NIXFILES_VERBOSE=1 for native output.'
    printf '> Preparing build monitor (first use)\n' >&2
    export NIXFILES_ROM_BOOTSTRAP=1
    exec nix shell --no-update-lock-file --no-write-lock-file --log-format bar-with-logs \
      .#operator-rom --command bash tools/operator/os.sh "$action" "$evaluator"
  fi
  exec python3 tools/operator/progress.py tools/operator/os.sh "$action" "$evaluator"
fi

if [[ $action == plan ]]; then
  exec bash tools/operator/remote-realise.sh --plan "${flags[@]}" "$target"
fi

source tools/operator/result.sh
begin_result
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

phases=local
if "$remote"; then phases=evaluation,remote,import,root; fi
if [[ $action != build ]]; then phases+=,activation; fi
phase_event init "$phases" "$host · $action · $evaluator"
log_format=bar
if [[ -n ${NIXFILES_UI_FD:-} ]]; then
  log_format=internal-json
else
  echo "==> $host: $action ($evaluator)" >&2
fi
if "$remote"; then
  source tools/operator/remote-realise.sh
  out=$(remote_realise "$target" "$evaluator" out "$result_dir/result")
elif [[ $evaluator == iets ]]; then
  phase_event start local "Evaluate and realise with iets"
  timing_flags=()
  if [[ ${NIXFILES_VERBOSE:-0} == 1 ]]; then timing_flags+=(--timings); fi
  out=$(phase_run "local-realisation (iets)" iets build --builder daemon --log-format "$log_format" "${timing_flags[@]}" --out-link "$result_dir/result" "$target")
else
  phase_event start local "Evaluate and realise with Nix"
  out=$(phase_run "local-realisation (nix)" nix build --store daemon --log-format "$log_format" --no-update-lock-file --no-write-lock-file \
    --print-out-paths --out-link "$result_dir/result" "$target")
fi

# Never activate a stale result, a different host, or a non-system output.
[[ $out =~ ^/nix/store/[0-9a-z]{32}-nixos-system-$host-[^/[:space:]]+$ ]] ||
  die 'Build did not return exactly one local system output.'
verify_result "$result_dir/result" "$out"
[[ -x $out/bin/switch-to-configuration ]] || die 'Output has no system activation program.'
if ! "$remote"; then phase_event done local "Output verified"; fi
if [[ $action != build ]]; then
  source tools/operator/store-policy.sh
  lock_system_profile
fi
publish_result "$out"
if [[ $action == build ]]; then
  printf '%s\n' "$out"
else
  # NH handles specialisations, elevation, test/boot phases and generation
  # bookkeeping using the exact realised store installable, not the flake.
  # Explicit confirmation/elevation overrides retain native output. Default sudo
  # uses the controlling terminal; the activation filter does not read stdin or
  # clear terminal lines. A terminal alone is not a reason to disable it.
  if [[ ${NIXFILES_VERBOSE:-0} == 1 || -n ${NH_ASK:-} || -n ${NH_ELEVATION_STRATEGY:-} ]]; then
    if [[ -z ${NIXFILES_PROFILE_EVENTS:-} ]]; then
      nh os "$action" "$out"
      exit 0
    fi
    phase_event start activation "NH · sudo may prompt"
    nh os "$action" "$out"
    phase_event done activation "Generation activated"
    exit 0
  fi

  phase_event start activation "NH · sudo may prompt"
  if [[ -n ${NIXFILES_UI_FD:-} ]]; then
    exec 2>&"$NIXFILES_TTY_FD" 1>&2
  else
    echo "==> activation ($action) ..." >&2
  fi
  # Filter only known successful activation chatter, not arbitrary stderr.
  # Preserve the complete transcript on failure and never retry activation.
  nh_args=(--no-rom --offline)
  if [[ ! -s /etc/specialisation && $(readlink -e /run/current-system || :) == "$out" ]]; then
    nh_args+=(--diff never)
    printf '> No package changes (same system closure)\n' >&2
  fi
  log="$result_dir/activation.log"
  if nh os "$action" "$out" "${nh_args[@]}" 2>&1 | tee "$log" | awk '
    { plain = $0; gsub(/\033\[[0-9;]*m/, "", plain) }
    plain == "> Building NixOS configuration" { next }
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
    phase_event done activation "Generation activated"
    if [[ -z ${NIXFILES_UI_FD:-} ]]; then
      printf '==> %s: %s complete\n' "$host" "$action" >&2
    fi
  else
    status=$?
    echo 'Activation or output handling failed. Full NH transcript:' >&2
    cat "$log" >&2
    exit "$status"
  fi
fi
