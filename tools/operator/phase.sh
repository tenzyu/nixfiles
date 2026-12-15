# A phase label and elapsed-time heartbeat; native tools still own progress.
# Stdout is untouched so callers can capture exact output paths.
phase_interval=15
# Profile is an optional projection of the existing lifecycle, not a second
# controller. /proc/uptime is a Linux boot-time clock with 10 ms resolution.
profile_event() {
  [[ -n ${NIXFILES_PROFILE_EVENTS:-} ]] || return 0
  local now unused cpu user nice system idle wait irq softirq steal rest resource kind a10 a60 a300 total
  local -a pressure=()
  read -r now unused </proc/uptime || return 0
  read -r cpu user nice system idle wait irq softirq steal rest </proc/stat || return 0
  for resource in cpu io memory; do
    if { read -r kind a10 a60 a300 total <"/proc/pressure/$resource"; } 2>/dev/null &&
       [[ $kind == some && $total =~ ^total=[0-9]+$ ]]; then
      pressure+=("${total#total=}")
    else
      pressure+=("-")
    fi
  done
  # Only static event keys, never telemetry endpoints or command arguments.
  { printf '%s\t%s\t%s\t%s %s %s %s %s %s %s %s\t%s %s %s\n' "$now" "$1" "$2" \
      "$user" "$nice" "$system" "$idle" "$wait" "$irq" "$softirq" "$steal" "${pressure[@]}" >>"$NIXFILES_PROFILE_EVENTS"; } 2>/dev/null || :
}
phase_event() {
  case "$1" in init|start|done|skip|pause|resume) profile_event "$1" "$2" ;; esac
  [[ -n ${NIXFILES_UI_FD:-} ]] || return 0
  local ack
  printf '%s\t%s\t%s\n' "$1" "${2:-}" "${3:-}" >&"$NIXFILES_UI_FD" || return 1
  IFS= read -r -u "$NIXFILES_UI_FD" ack && [[ $ack == ok ]]
}
phase_run() (
  local label=$1 status
  shift
  profile_event step_start "$label"
  if [[ -n ${NIXFILES_UI_FD:-} ]]; then
    if "$@"; then status=0; else status=$?; fi
    if (( status == 0 )); then profile_event step_end "$label"; else profile_event step_fail "$label"; fi
    exit "$status"
  fi
  local began=$SECONDS ticker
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
  if (( status == 0 )); then profile_event step_end "$label"; else profile_event step_fail "$label"; fi
  stop_ticker
  trap - EXIT
  if (( status == 0 )); then
    printf '%s: %ss\n' "$label" "$((SECONDS - began))" >&2
  else
    printf '%s: failed (%ss, exit %s)\n' "$label" "$((SECONDS - began))" "$status" >&2
  fi
  return "$status"
)
