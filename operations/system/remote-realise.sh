# Without a private output link, return the plan and skip realisation.
remote_realise() (
  set -euo pipefail
  local target=$1 evaluator=$2 output=$3 link=${4:-}

  # Use only the native system's existing one-machine policy. No new key or
  # trust configuration, and no implicit selection among different builders.
  if [[ -n $link ]]; then
    mapfile -t machines < <(grep -vE '^[[:space:]]*(#|$)' /etc/nix/machines)
    (( ${#machines[@]} == 1 )) || die 'Expected one configured remote builder.'
    read -r peer systems key jobs speed features required hostkey extra <<< "${machines[0]}"
    [[ $peer =~ ^ssh-ng://[a-zA-Z0-9._-]+@[a-zA-Z0-9._-]+$ &&
       $key =~ ^/root/\.ssh/[a-zA-Z0-9._-]+$ &&
       $jobs =~ ^[1-9][0-9]*$ && ${#jobs} -le 2 &&
       $required == - && $hostkey == - && -z ${extra:-} ]] ||
      die 'Unsupported machine specification; use native distributed builds.'
    phase_event peer "" "${peer##*@}"
    destination="${peer#ssh-ng://}"
    peer="$peer?ssh-key=$key&compress=true&max-connections=$jobs"
  fi

  elapsed() {
    printf '%s: %ss\n' "$1" "$((SECONDS - started))" >&2
    started=$SECONDS
  }
  started=$SECONDS
  log_format=bar
  build_log_format=bar-with-logs
  if [[ -n ${NIXFILES_UI_FD:-} ]]; then
    log_format=internal-json
    build_log_format=internal-json
  else
    echo '==> evaluation: resolve and register the locked derivation' >&2
  fi
  phase_event start evaluation "Resolve and register the locked derivation"
  if [[ $evaluator == iets && $target != /nix/store/*.drv ]]; then
    # One job registers its sources and returns the drvPath from that evaluation.
    # With worker recycling off, iets uses its parallel evaluator in-process.
    target=$(phase_run "instantiate (iets)" iets eval-jobs --flake --max-memory-size 0 \
      --eval-store daemon --log-format "$log_format" "$target" |
      jq -ser 'if length != 1 then error("Expected one flake job, got \(length)") else .[0] end |
        if .error then error(.error)
        elif .attr == "" and (.drvPath // "" | test("^/nix/store/[0-9a-z]{32}-[^/]+[.]drv$")) then .drvPath
        else error("Expected a single derivation at the requested attribute") end')
  fi
  # Native derivation show handles both a flake and an already instantiated drv.
  # Select a single static output explicitly; dynamic/CA outputs are not guessed.
  plan=$(phase_run "inspect derivation" nix derivation show --store daemon --no-update-lock-file --no-write-lock-file "$target" |
    jq -ce --arg output "$output" '
      def absolute: if startswith("/nix/store/") then . else "/nix/store/" + . end;
      (.derivations // .) | to_entries | select(length == 1) | .[0] |
      [(.value.inputs.drvs // .value.inputDrvs // {} | keys[]) | absolute |
       select(test("^/nix/store/[0-9a-z]{32}-linux-zen-[0-9.]+[.]drv$"))] as $kernels |
      {kernel: (if ($kernels | length) == 1 then $kernels[0] else null end),
       drv: (.key | absolute), out: (.value.outputs[$output].path | strings | absolute)}
      | select(.drv | test("^/nix/store/[0-9a-z]{32}-[^/]+[.]drv$"))
      | select(.out | test("^/nix/store/[0-9a-z]{32}-[^/]+$"))')
  if [[ -z ${NIXFILES_UI_FD:-} ]]; then elapsed evaluation; fi
  if [[ -z $link ]]; then
    jq . <<< "$plan"
    exit 0
  fi
  drv=$(jq -r .drv <<< "$plan")
  out=$(jq -r .out <<< "$plan")
  nix-store --store daemon --check-validity "$drv"
  phase_event done evaluation "Derivation registered"
  actual=
  if ! nix-store --store daemon --check-validity "$out" 2>/dev/null; then
    authenticate() {
      local stage=$1
      if ! sudo -n -v 2>/dev/null; then
        phase_event pause "$stage" "Enter sudo password"
        local prompt_fd=2
        if [[ -n ${NIXFILES_UI_FD:-} ]]; then
          prompt_fd=$NIXFILES_TTY_FD
        else
          echo "==> authentication (sudo): enter password" >&2
        fi
        sudo -v >&"$prompt_fd" 2>&1 || die "Authentication failed; no further store operations attempted."
        phase_event resume "$stage" "sudo authorised; awaiting native activity"
      fi
    }
    remote_nix() {
      sudo -n -- env 'NIX_SSHOPTS=-oBatchMode=yes -oStrictHostKeyChecking=yes -oIdentitiesOnly=yes' \
        /run/current-system/sw/bin/nix "$@"
    }
    # The remote daemon uses its own capacity settings, not the laptop's.
    phase_event start remote "Awaiting native build activity"
    authenticate remote
    phase_event telemetry remote "$destination $key"
    operator_dir=$(dirname -- "${BASH_SOURCE[0]}")

    kernel=$(jq -r '.kernel // empty' <<< "$plan")
    build_remote() {
      # One direct kernel derivation per request. Its build hook owns the
      # make jobserver. Keep download recovery around both requests.
      if [[ -n $kernel ]]; then
        remote_nix build --log-format "$build_log_format" --store "$peer" --eval-store daemon \
          --no-link --print-out-paths "$kernel^out,modules" >&2 || return
        kernel=
        # The kernel build may outlive the timestamp for the next sudo -n.
        authenticate remote || return
      fi
      remote_nix build --log-format "$build_log_format" --store "$peer" --eval-store daemon \
        --no-link --print-out-paths "$drv^$output"
    }
    realise_with_recovery() (
      local failures status sources path
      failures=$(mktemp) || exit 1
      trap 'rm -f -- "$failures"' EXIT
      # Preserve stdout for the exact output comparison and stream diagnostics.
      if { build_remote 2>&1 1>&3 | python3 "$operator_dir/recovery.py" observe "$failures" >&2; } 3>&1; then
        exit 0
      else
        status=${PIPESTATUS[0]}
      fi
      (( status != 0 )) || exit 1
      (( status < 128 )) || exit "$status"
      sources=$(python3 "$operator_dir/recovery.py" recover "$drv" "$failures") || exit "$status"
      [[ -n $sources ]] || exit "$status"
      while read -r path; do
        [[ $path =~ ^/nix/store/[a-z0-9]{32}-[A-Za-z0-9+._=-]+$ ]] || exit "$status"
        authenticate remote || exit "$status"
        remote_nix copy --to "$peer" "$path" >&2 || exit "$status"
      done <<< "$sources"
      authenticate remote || exit "$status"
      build_remote
    )
    actual=$(phase_interval=0 phase_run "remote-realisation (builder)" realise_with_recovery)
    [[ $actual == "$out" ]] || die 'Remote output differs from the evaluated plan.'
    phase_event done remote "Remote output verified"
    # Signed HTTP caches (including an enrolled selector4nix/Harmonia)
    # share the native scheduler; SSH-NG remains the last-resort provider.
    # The SSH-NG AddMultipleToStore RPC is single threaded. Treat the
    # authenticated builder as a low-priority, per-invocation substituter
    # instead, so native Nix schedules missing dependencies in parallel.
    # Use the local Store directly here: SSH options must reach the process
    # opening the connections, rather than being lost at the daemon boundary.
    # Only the already trusted builder may provide unsigned outputs.
    phase_event start import "Awaiting native substitution activity"
    authenticate import
    phase_interval=0 phase_run "runtime-closure-import (parallel substitution)" remote_nix build --log-format "$build_log_format" \
      --store local --max-jobs 0 --option builders "" \
      --option narinfo-cache-negative-ttl 0 \
      --option extra-substituters "$peer&priority=1000&trusted=true" \
      --no-link "$out" >&2
    nix-store --store daemon --check-validity "$out"
    phase_event done import "Output valid in local store"
  else
    nix-store --store daemon --check-validity "$out"
    phase_event skip remote "Local output valid"
    phase_event skip import "Local output valid"
    if [[ -z ${NIXFILES_UI_FD:-} ]]; then
      echo 'Output already valid; no remote build or transfer.' >&2
    fi
  fi
  phase_event start root "Register result GC root"
  phase_run "local-root" nix build --store daemon --offline --out-link "$link" "$out" >&2
  verify_result "$link" "$out"
  if [[ $actual && $1 == .#nixosConfigurations.neko5.config.system.build.toplevel && $output == out ]]; then
    if ! timeout 10s sudo -n -- /run/current-system/sw/bin/ssh -nT -oBatchMode=yes \
      -oStrictHostKeyChecking=yes -oIdentitiesOnly=yes -oClearAllForwardings=yes -oControlPath=none \
      -oConnectTimeout=3 -i "$key" -- "$destination" nixfiles-retain-neko5-v1 "$out" >/dev/null; then
      echo "Warning: builder could not retain neko5 for the next build." >&"${NIXFILES_TTY_FD:-2}"
    fi
  fi
  phase_event done root "Result verified"
  printf '%s\n' "$out"
)
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  set -euo pipefail
  source "$(dirname -- "${BASH_SOURCE[0]}")/phase.sh"
  source "$(dirname -- "${BASH_SOURCE[0]}")/result.sh"
  usage() {
    echo 'Usage: bash operations/system/remote-realise.sh [--plan] [--iets] INSTALLABLE [OUTPUT=out]' >&2
    exit 2
  }
  die() { echo "$*" >&2; exit 1; }
  plan_only=false
  evaluator=nix
  while [[ $# -gt 0 ]]; do
    case "$1" in
      --plan) plan_only=true; shift ;;
      --iets) evaluator=iets; shift ;;
      --*) usage ;;
      *) break ;;
    esac
  done
  (( $# == 1 || $# == 2 )) || usage
  target=$1
  output=${2:-out}
  [[ $target != -* && $output =~ ^[a-zA-Z0-9_+-]+$ ]] || usage
  [[ $target != *'^'* ]] || die 'Select the output with the second argument.'
  if "$plan_only"; then
    remote_realise "$target" "$evaluator" "$output"
  else
    begin_result
    out=$(remote_realise "$target" "$evaluator" "$output" "$result_dir/result")
    publish_result "$out"
    printf '%s\n' "$out"
  fi
fi
