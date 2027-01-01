# Local NixOS lifecycle adapter. Native Nix and NH own the actual state.
set -euo pipefail
trap 'exit 130' INT
trap 'exit 143' TERM
operator=$(cd "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
source "$operator/phase.sh"

usage() {
  echo 'Usage: bash modules/ops/system/os.sh {plan|build|switch|boot} [iets|nix] [--profile (switch only)] [--] [--impure] | switch --rollback HOST GENERATION' >&2
  exit 2
}
die() { echo "$*" >&2; exit 1; }

verify_system() {
  [[ $1 =~ ^/nix/store/[0-9a-z]{32}-nixos-system-$host-[^/[:space:]]+$ ]] ||
    die 'Expected exactly one local system output.'
  [[ -x $1/bin/switch-to-configuration ]] || die 'System has no activation program.'
}

(( $# >= 1 )) || usage
action=$1
shift
case "$action" in plan|build|switch|boot) ;; *) usage ;; esac
if [[ $action == switch && ${1:-} == --rollback ]]; then
  (( $# == 3 )) || usage
  [[ $2 =~ ^[a-zA-Z0-9_-]+$ && $3 =~ ^[1-9][0-9]*$ ]] || usage
  host=$(hostname -s)
  [[ $host == "$2" ]] || die "Expected $2, running on $host."
  source "$operator/store-policy.sh"
  lock_system_profile
  profile=/nix/var/nix/profiles/system
  current=/run/current-system
  [[ $profile -ef $current ]] || die 'Active system differs from the selected profile. Inspect boot changes first.'
  selected=$(readlink -- "$profile")
  previous=$(/run/current-system/sw/bin/nixos-rebuild list-generations --json |
    jq -se --arg selected "${selected##*/}" '
      select(length == 1) | .[0] | arrays
      | select(all(.[]; (.current | type == "boolean") and
          (.generation | type == "number" and . > 0 and . == floor)))
      | select(length == (unique_by(.generation) | length))
      | (map(select(.current)) | select(length == 1) | .[0].generation) as $current
      | select($selected == "system-\($current)-link")
      | map(.generation | select(. < $current)) | max
    ') || die 'Cannot determine the previous system generation.'
  [[ $previous == "$3" ]] || die 'Review the previous generation with just store generations.'
  candidate=$(readlink -e -- "$profile-$previous-link")
  verify_system "$candidate"
  sudo -- /run/current-system/sw/bin/nixos-rebuild switch --rollback
  [[ $(basename -- "$(readlink -- "$profile")") == "system-$previous-link" &&
    $profile -ef $candidate && $current -ef $candidate ]] ||
    die 'Rollback mismatch. Inspect the profile and active system before retrying.'
  exit 0
fi
evaluator=
eval_flags=()
profile=false
while (( $# )); do
  case "$1" in
    iets|nix) [[ -z $evaluator ]] || usage; evaluator=$1 ;;
    --) [[ ${2:-} == --impure ]] || usage ;;
    --impure) (( ${#eval_flags[@]} == 0 )) || usage; eval_flags+=(--impure) ;;
    --profile) [[ $action == switch && $profile == false ]] || usage; profile=true ;;
    *) usage ;;
  esac
  shift
done
evaluator=${evaluator:-iets}
if "$profile"; then
  command -v python3 >/dev/null || die 'Profiling requires python3.'
  exec python3 "$operator/switch_profile.py" "${BASH_SOURCE[0]}" "$action" "$evaluator" "${eval_flags[@]}"
fi

cd "$operator/../../.."
operator=${operator#"$PWD"/}
host=$(hostname -s)
[[ $host =~ ^[a-zA-Z0-9_-]+$ ]] || die 'Invalid local hostname.'
target=".#nixosConfigurations.$host.config.system.build.toplevel"

if [[ $evaluator == iets ]]; then
  command -v iets >/dev/null || die 'iets is unavailable; retry with the nix evaluator.'
fi

native_nh=false
if [[ ${NIXFILES_VERBOSE:-0} == 1 || -n ${NH_ASK:-} || -n ${NH_ELEVATION_STRATEGY:-} ]]; then
  native_nh=true
fi
if [[ $action != plan && -z ${NIXFILES_UI_FD:-} && -t 2 && ${TERM:-dumb} != dumb &&
      "$native_nh" == false &&
      -z ${NH_ELEVATION_PROGRAM:-} && -z ${NH_SUDO_ASKPASS:-} &&
      -z ${NH_SUDOOPTS:-} && -z ${NIX_SUDOOPTS:-} ]] && command -v python3 >/dev/null; then
  if ! command -v nixfiles-rom >/dev/null; then
    [[ ${NIXFILES_ROM_BOOTSTRAP:-0} != 1 ]] || die 'Build monitor unavailable; use NIXFILES_VERBOSE=1 for native output.'
    printf '> Preparing build monitor (first use)\n' >&2
    export NIXFILES_ROM_BOOTSTRAP=1
    exec nix shell --no-update-lock-file --no-write-lock-file --log-format bar-with-logs \
      "${eval_flags[@]}" .#operator-rom --command bash "$operator/os.sh" "$action" "$evaluator" "${eval_flags[@]}"
  fi
  exec python3 "$operator/progress.py" "$operator/os.sh" "$action" "$evaluator" "${eval_flags[@]}"
fi

if [[ $action == plan ]]; then
  source "$operator/remote-realise.sh"
  remote_realise "$target" "$evaluator" out "" "${eval_flags[@]}"
  exit 0
fi

source "$operator/result.sh"
begin_result
if [[ $action != build ]]; then
  command -v nh >/dev/null || die 'NH is required for activation.'
fi

# Select the route before starting. Never fall back to another route after
# a failed build or transfer. Native distributed scheduling remains explicit.
route=local
if grep -qvE '^[[:space:]]*(#|$)' /etc/nix/machines 2>/dev/null; then
  route=remote
else
  status=$?
  if (( status != 1 )) && [[ -e /etc/nix/machines || -L /etc/nix/machines ]]; then
    die 'Cannot inspect /etc/nix/machines.'
  fi
fi

phase_event init "$route" "$host · $action · $evaluator"
log_format=bar
if [[ -n ${NIXFILES_UI_FD:-} ]]; then
  log_format=internal-json
else
  echo "==> $host: $action ($evaluator)" >&2
fi
if [[ $route == remote ]]; then
  source "$operator/remote-realise.sh"
  out=$(remote_realise "$target" "$evaluator" out "$result_dir/result" "${eval_flags[@]}")
elif [[ $evaluator == iets ]]; then
  phase_event start local "Evaluate and realise with iets"
  timing_flags=()
  if [[ ${NIXFILES_VERBOSE:-0} == 1 ]]; then timing_flags+=(--timings); fi
  out=$(phase_run "local-realisation (iets)" iets build --builder daemon --log-format "$log_format" "${timing_flags[@]}" "${eval_flags[@]}" --out-link "$result_dir/result" "$target")
else
  phase_event start local "Evaluate and realise with Nix"
  out=$(phase_run "local-realisation (nix)" nix build --store daemon --log-format "$log_format" --no-update-lock-file --no-write-lock-file \
    "${eval_flags[@]}" --print-out-paths --out-link "$result_dir/result" "$target")
fi

# Never activate a stale result, a different host, or a non-system output.
verify_system "$out"
verify_result "$result_dir/result" "$out"
if [[ $route == local ]]; then phase_event done local "Output verified"; fi
if [[ $action != build ]]; then
  source "$operator/store-policy.sh"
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
  phase_event start activation "NH · sudo may prompt"
  if "$native_nh"; then
    nh os "$action" "$out"
    phase_event done activation "Generation activated"
    exit 0
  fi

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
