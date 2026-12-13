# A phase label and elapsed-time heartbeat; native tools still own progress.
# Stdout is untouched so callers can capture exact output paths.
phase_interval=15
phase_event() {
  [[ -n ${NIXFILES_UI_FD:-} ]] || return 0
  local ack
  printf '%s\t%s\t%s\n' "$1" "${2:-}" "${3:-}" >&"$NIXFILES_UI_FD" || return 1
  IFS= read -r -u "$NIXFILES_UI_FD" ack && [[ $ack == ok ]]
}
phase_run() (
  local label=$1
  shift
  if [[ -n ${NIXFILES_UI_FD:-} ]]; then
    case "$label" in
      "resolve (iets)") phase_event detail "" "Resolve locked input" || exit 1 ;;
      "register derivations (iets)") phase_event detail "" "Register derivations" || exit 1 ;;
      "inspect derivation") phase_event detail "" "Inspect output identity" || exit 1 ;;
    esac
    "$@"
    exit $?
  fi
  local began=$SECONDS ticker status
  printf '==> %s ...\n' "$label" >&2
  if (( phase_interval > 0 )); then
    (
      nap=
      trap 'if [[ -n $nap ]]; then kill "$nap" 2>/dev/null || :; fi; exit 0' TERM HUP
      while :; do
        sleep "$phase_interval" &
        nap=$!
        wait "$nap" || exit 0
        nap=
        # This is a wait timer, not evidence of forward progress. Native Nix
        # can be silent while discovering the closure or waiting on a daemon.
        printf '    %s: waiting (%ss elapsed)\n' "$label" "$((SECONDS - began))" >&2
      done
    ) </dev/null >/dev/null &
    ticker=$!
  fi
  stop_ticker() {
    [[ -n ${ticker:-} ]] || return 0
    kill "$ticker" 2>/dev/null || :
    wait "$ticker" 2>/dev/null || :
  }
  trap stop_ticker EXIT
  # The real command stays in the foreground, with its stdin and terminal.
  if "$@"; then status=0; else status=$?; fi
  stop_ticker
  trap - EXIT
  if (( status == 0 )); then
    printf '%s: %ss\n' "$label" "$((SECONDS - began))" >&2
  else
    printf '%s: failed (%ss, exit %s)\n' "$label" "$((SECONDS - began))" "$status" >&2
  fi
  return "$status"
)
