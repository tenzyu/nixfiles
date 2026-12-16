# Realise one output on the configured SSH-NG store, then import its closure.
remote_realise() (
  set -euo pipefail
  # The same descriptor may already be held by the OS adapter.
  source "$(dirname -- "${BASH_SOURCE[0]}")/phase.sh"
  source "$(dirname -- "${BASH_SOURCE[0]}")/result.sh"
  usage() {
    echo 'Usage: bash tools/operator/remote-realise.sh [--plan] [--iets] INSTALLABLE [OUTPUT=out]' >&2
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
  if ! "$plan_only"; then lock_result; fi

  # Use only the native system's existing one-machine policy. No new key or
  # trust configuration, and no implicit selection among different builders.
  if ! "$plan_only"; then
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
    # Register sources and ATerms as the operator, never evaluate a flake via sudo.
    timing_flags=()
    if [[ ${NIXFILES_VERBOSE:-0} == 1 ]]; then timing_flags+=(--timings); fi
    resolved=$(phase_run "resolve (iets)" iets plumbing resolve --log-format "$log_format" --walk context "$target")
    drv=$(jq -er '.roots | select(length == 1) | .[0].drv' <<< "$resolved")
    phase_run "register derivations (iets)" iets build --builder daemon --no-build --log-format "$log_format" "${timing_flags[@]}" "$target" >&2
    target=$drv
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
  if "$plan_only"; then
    jq . <<< "$plan"
    exit 0
  fi
  drv=$(jq -r .drv <<< "$plan")
  out=$(jq -r .out <<< "$plan")
  nix-store --store daemon --check-validity "$drv"
  phase_event done evaluation "Derivation registered"
  if ! nix-store --store daemon --check-validity "$out" 2>/dev/null; then
    authenticate() {
      local stage=$1
      if ! sudo -n -v 2>/dev/null; then
        phase_event pause "$stage" "Enter sudo password"
        if [[ -z ${NIXFILES_UI_FD:-} ]]; then
          echo "==> authentication (sudo): enter password" >&2
        fi
        if [[ -n ${NIXFILES_UI_FD:-} ]]; then
          sudo -v >&"$NIXFILES_TTY_FD" 2>&1 || die "Authentication failed; no further store operations attempted."
        else
          sudo -v || die "Authentication failed; no further store operations attempted."
        fi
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
    # Query exact outputs in the registered DAG, including when neko7 still
    # runs a generation without the shared cache. Never evaluate as root.
    operator_dir=$(dirname -- "${BASH_SOURCE[0]}")
    warm_cache() {
      local policy cache pin candidates path
      local -a packages
      policy=$operator_dir/../../modules/50-features/nix/_internal/shared-caches.json
      cache=$(jq -er .tenzyu.url "$policy") || return
      pin=$(jq -er .tenzyu.key "$policy") || return
      candidates=$(nix-store -qR "$drv" | awk '/^\/nix\/store\/[a-z0-9]+-(jay|rom|nixfiles-rom|linux-zen)-[0-9.]+\.drv$/') || return
      [[ -n $candidates ]] || return 0
      mapfile -t packages <<< "$candidates"
      while read -r path; do
        [[ $path =~ ^/nix/store/[a-z0-9]{32}-[A-Za-z0-9+._=-]+$ ]] || continue
        [[ $path != *-linux-zen-*-dev && $path != *-linux-zen-*-kcache ]] || continue
        if remote_nix path-info --store "$peer" "$path" >/dev/null 2>&1; then continue; fi
        if nix store verify --store "$cache" --sigs-needed 1 --no-contents \
          --option trusted-public-keys "$pin" --option narinfo-cache-negative-ttl 0 \
          --option connect-timeout 4 --option download-attempts 1 "$path" &&
          nix build --store daemon --max-jobs 0 --builders "" --no-link \
            --option narinfo-cache-negative-ttl 0 --option extra-substituters "$cache" \
            --option extra-trusted-public-keys "$pin" "$path"; then
          remote_nix copy --substitute-on-destination --to "$peer" "$path" || return
        fi
      done < <(nix-store -q --outputs "${packages[@]}")
    }
    warm_cache >&2 || echo 'Shared cache unavailable; continuing with native realisation.' >&2

    kernel=$(jq -r '.kernel // empty' <<< "$plan")
    build_remote() {
      # One direct kernel derivation per request. Its build hook owns the
      # make jobserver. Keep download recovery around both requests.
      if [[ -n $kernel ]]; then
        remote_nix build --log-format "$build_log_format" --store "$peer" --eval-store daemon \
          --no-link --print-out-paths "$kernel^out,modules" >&2 || return
        kernel=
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
      authenticate remote || exit "$status"
      while read -r path; do
        [[ $path =~ ^/nix/store/[a-z0-9]{32}-[A-Za-z0-9+._=-]+$ ]] || exit "$status"
        remote_nix copy --to "$peer" "$path" >&2 || exit "$status"
      done <<< "$sources"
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
  phase_run "local-root" nix build --store daemon --offline --out-link "$PWD/result" "$out" >&2
  verify_result "$out"
  phase_event done root "Result verified"
  printf '%s\n' "$out"
)
if [[ "${BASH_SOURCE[0]}" == "$0" ]]; then
  remote_realise "$@"
fi
