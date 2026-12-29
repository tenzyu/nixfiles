# All store mutations stay under the temporary directory.
set -euo pipefail
work=$(mktemp -d)
trap 'rm -rf -- "$work"' EXIT
export NIX_CONFIG="experimental-features = nix-command flakes
sandbox = true
sandbox-fallback = false
build-users-group =
substituters = file://$work/cache
require-sigs = true
max-substitution-jobs = 4
"
src="local?root=$work/source"
dst="local?root=$work/destination"
# The native ssh-ng localhost transport starts the stdio daemon locally.
peer="ssh-ng://localhost?remote-store=local%3Froot%3D$work/source&max-connections=4&compress=true&priority=1000"
mkdir -p "$work/cache"
private=${1:?provide an unsigned, input-addressed, reference-free fixture}
[[ $private =~ ^/nix/store/[a-z0-9]{32}-[a-zA-Z0-9._+?=-]+$ ]]
mkdir -p "$work/source/nix/store"
cp "$private" "$work/source$private"
printf '%s\n\n0\n' "$private" | nix-store --store "$src" --register-validity
nix path-info --store "$src" --json --json-format 1 "$private" |
  jq -e --arg p "$private" '.[$p] | .ca == null and .signatures == [] and .references == []' >/dev/null
expr='let paths = builtins.genList (i: builtins.toFile ("leaf-" + toString i) (builtins.concatStringsSep "" (builtins.genList (_: "fixture payload " + toString i) 16384))) 12; in builtins.toFile "fixture-root" (builtins.concatStringsSep "\n" (paths ++ [(builtins.storePath "'$private'")]))'
root=$(nix eval --store "$src" --impure --raw --expr "$expr")
echo "root=$root"
nix path-info --store "$src" --recursive "$root"
nix path-info --store "$peer" "$root"
mapfile -t paths < <(nix-store --store "$src" -q --references "$root")
for p in "${paths[@]}"; do
  case "$p" in *-leaf-[02468]|*-leaf-10) nix copy --from "$src" --to "file://$work/cache" "$p" ;; esac
done
echo '=== unsigned output rejected without private store trust ==='
# Nix disables substitution automatically in an offline build sandbox.
flags=(--option substitute true --store "$dst" --max-jobs 0 --option builders "" --no-link)
if nix build "${flags[@]}" --option extra-substituters "$peer" "$private" >"$work/reject.log" 2>&1; then
  echo 'Unexpected unsigned import success'; cat "$work/reject.log"; exit 1
fi
cat "$work/reject.log"
grep -F "not signed by any of the keys" "$work/reject.log" >/dev/null
echo '=== native mixed-provider substitution ==='
nix build "${flags[@]}" --option extra-substituters "$peer&trusted=true" --print-out-paths --log-format internal-json "$root" >"$work/out" 2>"$work/log"
cat "$work/out"
test "$(cat "$work/out")" = "$root"
nix path-info --store "$dst" --recursive "$root"
cmp "$work/source$root" "$work/destination$root"
python3 - "$work/log" <<'PY'
import json,sys
active=set(); peak=0; providers=set(); active_provider={}; peak_ssh=0; mixed=False
for l in open(sys.argv[1]):
 if not l.startswith("@nix "): continue
 e=json.loads(l[5:]); a=e.get("action"); i=e.get("id")
 if a=="start" and e.get("type")==100:
  active.add(i); peak=max(peak,len(active))
  fields=e.get("fields",[])
  providers.update(str(f) for f in fields if isinstance(f,str) and ("file://" in f or "ssh-ng://" in f))
  active_provider[i]=fields[1]
  peak_ssh=max(peak_ssh,sum("ssh-ng://" in v for v in active_provider.values()))
  mixed |= any("ssh-ng://" in v for v in active_provider.values()) and any("file://" in v for v in active_provider.values())
  print(e.get("text",""),fields)
 elif a=="stop": active.discard(i); active_provider.pop(i,None)
print("peak copy activities:", peak, "peak SSH-NG:", peak_ssh,
      "overlapping providers:", mixed, "providers:", sorted(providers))
assert peak > 1 and peak_ssh > 1 and len(providers) == 2
PY
TERM=dumb nixfiles-rom --platform nix --legend compact --summary concise < "$work/log" > "$work/report" 2>&1
grep -F "Finished after" "$work/report"
if grep -E '@nix |unfinished activities' "$work/report"; then exit 1; fi
echo 'PASS: opaque output substituted from private SSH-NG and public cache, strict signatures default'
