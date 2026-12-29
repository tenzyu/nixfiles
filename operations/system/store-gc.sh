mode=${1-gc}
if (( $# > 1 )) || [[ $mode != gc && $mode != all ]]; then
  echo 'Usage: nixfiles-store-gc [gc|all]' >&2
  exit 2
fi
export NIX_REMOTE=daemon
if [[ ! -t 0 || ! -t 1 ]]; then
  echo 'GC requires an interactive local operator terminal.' >&2
  exit 2
fi
current=/run/current-system
booted=/run/booted-system
profile=/nix/var/nix/profiles/system
generation=$(consistent_generation "$current" "$booted" "$profile")
printf 'Local daemon GC. Generation: %s\n' "$generation"
confirmation=GC
if [[ $mode == all ]]; then
  confirmation='GC ALL'
  echo 'Old profile generations (including rollback systems) and your iets caches will be removed.'
  echo 'Current selections, project links and direnv roots are preserved. Store optimisation follows GC.'
  clean=(nh clean all --keep 1 --keep-since 0s --no-gcroots --no-direnv --optimise)
  sweep=(iets cache gc --ttl 0)
  "${clean[@]}" --dry
  "${sweep[@]}" --dry-run
fi
df -h /nix/store
preview=$(mktemp)
trap 'rm -f -- "$preview"' EXIT
nix-store --store daemon --gc --print-dead > "$preview"
printf 'Native dead-path snapshot: %s entries (not a reclaimed-byte estimate).\n' "$(wc -l < "$preview")"
less -F "$preview"
printf 'This snapshot precedes any cleanup. Type %s exactly: ' "$confirmation"
IFS= read -r answer
[[ "$answer" == "$confirmation" ]] || { echo 'Cancelled; no GC performed.'; exit 2; }
if [[ $mode == all ]]; then lock_system_profile; fi
# Recheck after deliberation. Nix itself re-evaluates liveness at execution.
[[ "$(consistent_generation "$current" "$booted" "$profile")" == "$generation" ]] || {
  echo 'Generation changed; inspect again.' >&2; exit 1;
}
if [[ $mode == all ]]; then
  "${sweep[@]}"
  "${clean[@]}"
else
  sudo -- /run/current-system/sw/bin/nix-store --store daemon --gc
fi
df -h /nix/store
