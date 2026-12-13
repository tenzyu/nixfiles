# Realise one output on the configured SSH-NG store, then import its closure.
set -euo pipefail
source "$(dirname -- "${BASH_SOURCE[0]}")/phase.sh"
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
if ! "$plan_only"; then
  [[ ! -e result || -L result ]] || die 'Refusing to replace a non-symlink result.'
fi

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
  peer="$peer?ssh-key=$key&compress=true&max-connections=$jobs"
fi

elapsed() {
  printf '%s: %ss\n' "$1" "$((SECONDS - started))" >&2
  started=$SECONDS
}
started=$SECONDS
echo '==> evaluation: resolve and register the locked derivation' >&2
if [[ $evaluator == iets && $target != /nix/store/*.drv ]]; then
  # Register sources and ATerms as the operator, never evaluate a flake via sudo.
  timing_flags=()
  if [[ ${NIXFILES_VERBOSE:-0} == 1 ]]; then timing_flags+=(--timings); fi
  resolved=$(phase_run "resolve (iets)" iets plumbing resolve --log-format bar --walk context "$target")
  drv=$(jq -er '.roots | select(length == 1) | .[0].drv' <<< "$resolved")
  phase_run "register derivations (iets)" iets build --builder daemon --no-build --log-format bar "${timing_flags[@]}" "$target" >&2
  target=$drv
fi
# Native derivation show handles both a flake and an already instantiated drv.
# Select a single static output explicitly; dynamic/CA outputs are not guessed.
plan=$(phase_run "inspect derivation" nix derivation show --store daemon --no-update-lock-file --no-write-lock-file "$target" |
  jq -ce --arg output "$output" '
    def absolute: if startswith("/nix/store/") then . else "/nix/store/" + . end;
    (.derivations // .) | to_entries | select(length == 1) | .[0] |
    {drv: (.key | absolute), out: (.value.outputs[$output].path | strings | absolute)}
    | select(.drv | test("^/nix/store/[0-9a-z]{32}-[^/]+[.]drv$"))
    | select(.out | test("^/nix/store/[0-9a-z]{32}-[^/]+$"))')
elapsed evaluation
if "$plan_only"; then
  jq . <<< "$plan"
  exit 0
fi
drv=$(jq -r .drv <<< "$plan")
out=$(jq -r .out <<< "$plan")
nix-store --store daemon --check-validity "$drv"
if ! nix-store --store daemon --check-validity "$out" 2>/dev/null; then
  authenticate() {
    if ! sudo -n -v 2>/dev/null; then
      echo "==> authentication (sudo): enter password" >&2
      sudo -v || die "Authentication failed; no further store operations attempted."
    fi
  }
  remote_nix() {
    sudo -n -- env 'NIX_SSHOPTS=-oBatchMode=yes -oStrictHostKeyChecking=yes -oIdentitiesOnly=yes' \
      /run/current-system/sw/bin/nix "$@"
  }
  # The remote daemon uses its own capacity settings, not the laptop's.
  authenticate
  actual=$(phase_interval=0 phase_run "remote-realisation (builder)" remote_nix build --log-format bar-with-logs --store "$peer" --eval-store daemon \
    --no-link --print-out-paths "$drv^$output")
  [[ $actual == "$out" ]] || die 'Remote output differs from the evaluated plan.'
  # Signed HTTP caches (including an enrolled selector4nix/Harmonia)
  # share the native scheduler; SSH-NG remains the last-resort provider.
  # The SSH-NG AddMultipleToStore RPC is single threaded. Treat the
  # authenticated builder as a low-priority, per-invocation substituter
  # instead, so native Nix schedules missing dependencies in parallel.
  # Use the local Store directly here: SSH options must reach the process
  # opening the connections, rather than being lost at the daemon boundary.
  # Only the already trusted builder may provide unsigned outputs.
  authenticate
  phase_interval=0 phase_run "runtime-closure-import (parallel substitution)" remote_nix build --log-format bar-with-logs \
    --store local --max-jobs 0 --option builders "" \
    --option narinfo-cache-negative-ttl 0 \
    --option extra-substituters "$peer&priority=1000&trusted=true" \
    --no-link "$out" >&2
else
  echo 'Output already valid; no remote build or transfer.' >&2
fi
nix-store --store daemon --check-validity "$out"
phase_run "local-root" nix build --store daemon --offline --out-link "$PWD/result" "$out" >&2
[[ $(readlink -e result) == "$out" ]] || die 'Result link does not match the plan.'
printf '%s\n' "$out"
