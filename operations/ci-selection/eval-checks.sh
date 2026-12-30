#!/usr/bin/env bash
set -euo pipefail

# Leave headroom outside the scope on this shared, swapless builder.
awk '/^MemAvailable:/ { ok = $2 >= 18 * 1024 * 1024 } END { exit !ok }' /proc/meminfo || {
  echo "eval-checks requires 18 GiB available" >&2
  exit 75
}

target='.#checks.x86_64-linux'
flags=(--option allow-import-from-derivation false --json)
tmp=$(mktemp -d)
trap 'rm -rf -- "$tmp"' EXIT

# Compare against native membership without forcing derivations in Nix.
nix eval "${flags[@]}" --no-update-lock-file "$target" \
  --apply 'checks: builtins.attrNames (builtins.removeAttrs checks ["validation"])' >"$tmp/names"

# Separate processes release framework fixtures before the other checks.
export IETS_NIX_FALLBACK=never
for group in framework remaining; do
  iets eval "${flags[@]}" --readonly-mode --workers 1 \
    "$target.validation.evalGroups.$group" >"$tmp/$group"
done

jq -es --slurpfile names "$tmp/names" '
  if length != 2 or any(.[]; type != "array") then error("invalid evaluator response") else add end
  | if (map(.name) | sort) != $names[0] then error("missing, duplicate or unexpected checks")
    elif any(.[]; has("error") or (.drvPath | test("^/nix/store/[0-9a-z]{32}-.+[.]drv$") | not))
      then error("invalid check derivation")
    else map({key: .name, value: .drvPath}) | from_entries end
' "$tmp/framework" "$tmp/remaining"
