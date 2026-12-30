#!/usr/bin/env bash
set -euo pipefail

# Leave 3 GiB outside the hard limit on this shared, swapless builder.
awk '/^MemAvailable:/ { ok = $2 >= 18 * 1024 * 1024 } END { exit !ok }' /proc/meminfo || {
  echo "eval-checks requires 18 GiB available" >&2
  exit 75
}

target='.#checks.x86_64-linux'
flags=(--option allow-import-from-derivation false --option eval-cache false)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT
# The aggregate would re-evaluate all focused jobs in a single worker.
select='checks: builtins.removeAttrs checks ["validation"]'
nix eval "${flags[@]}" --json "$target" --apply "checks: builtins.attrNames (($select) checks)" >"$tmp/names"
nix shell --inputs-from . --no-update-lock-file --option allow-import-from-derivation false nixpkgs#nix-eval-jobs --command \
  nix-eval-jobs "${flags[@]}" --workers 2 --max-memory-size 6144 \
  --select "$select" --gc-roots-dir "$tmp/roots" --flake "$target" >"$tmp/jobs"

# Evaluation errors can be successful process exits. Reject incomplete streams too.
jq -es --slurpfile names "$tmp/names" '
  if any(has("error")) then error(map(select(has("error"))) | tostring)
  elif (map(.attrPath) | sort) != ($names[0] | map([.]) | sort)
    then error("missing, duplicate or unexpected checks")
  elif any(.drvPath | endswith(".drv") | not) then error("invalid derivation")
  else map({key: .attrPath[0], value: .drvPath}) | from_entries end
' "$tmp/jobs"
