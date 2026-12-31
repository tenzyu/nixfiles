# Run in the isolated neko7 loopback execution profile, not on a live daemon.
set -euo pipefail
selector=$(realpath "$1")/bin/selector4nix
harmonia=$(realpath "$2")/bin/harmonia-cache
private=$3
work=$(mktemp -d)
pids=()
cleanup() {
  for pid in "${pids[@]}"; do kill "$pid" 2>/dev/null || :; done
  for pid in "${pids[@]}"; do wait "$pid" 2>/dev/null || :; done
  rm -rf "$work"
}
trap cleanup EXIT
export NIX_CONFIG='experimental-features = nix-command flakes
sandbox = true
sandbox-fallback = false
build-users-group =
substituters =
require-sigs = true
max-substitution-jobs = 4
'
src="local?root=$work/source"
dst="local?root=$work/destination"
nix path-info --json --json-format 1 "$private" |
  jq -e --arg p "$private" '.[$p] | .ca == null and .signatures == [] and .references == []' >/dev/null
nix copy --from local --to "$src" --no-check-sigs "$private"
python3 - "$work" <<'PY'
import pathlib,sys
d=pathlib.Path(sys.argv[1])
(d/"public-data").write_bytes(b"public payload\n"*8192)
(d/"private-data").write_bytes(b"compressible private payload\n"*65536)
PY
public=$(nix store add --store "$src" --mode flat "$work/public-data")
large=$(nix store add --store "$src" --mode flat "$work/private-data")
mkdir "$work/public-cache"
nix copy --from "$src" --to "file://$work/public-cache" "$public"
root=$(nix eval --store "$src" --impure --raw --expr \
  "builtins.toFile \"cache-fixture-root\" (builtins.concatStringsSep \"\\n\" (map builtins.storePath [ \"$private\" \"$public\" \"$large\" ]))")
umask 077
nix key generate-secret --key-name fixture-cache-1 > "$work/secret"
key=$(nix key convert-secret-to-public < "$work/secret")
cat > "$work/harmonia.toml" <<CONF
bind = "127.0.0.1:15000"
workers = 2
priority = 90
enable_compression = true
real_nix_store = "$work/source/nix/store"
nix_db_path = "$work/source/nix/var/nix/db/db.sqlite"
sign_key_paths = ["$work/secret"]
CONF
cat > "$work/selector.toml" <<'CONF'
[server]
ip = "127.0.0.1"
port = 15496
[network]
chunked_streaming = false
tolerance_msecs = 10
nar_info_timeout_secs = 8
[proxy]
rewrite_to_target = "upstream"
resolution_policy = "preference"
[cache]
nar_info_ttl_secs = 30
nar_file_ttl_secs = 30
[[substituters]]
url = "http://127.0.0.1:15001/"
priority = 40
[[substituters]]
url = "http://127.0.0.1:15000/"
priority = 50
CONF
"$selector" --config-file "$work/selector.toml" check
CONFIG_FILE="$work/harmonia.toml" "$harmonia" > "$work/harmonia.log" 2>&1 &
pids+=("$!")
python3 -m http.server 15001 --bind 127.0.0.1 --directory "$work/public-cache" >"$work/public.log" 2>&1 &
pids+=("$!")
"$selector" --config-file "$work/selector.toml" --no-log-timestamp >"$work/selector.log" 2>&1 &
pids+=("$!")
for port in 15000 15001 15496; do
  if ! curl -fsS --retry 5 --retry-connrefused --retry-delay 1 --max-time 3 "http://127.0.0.1:$port/nix-cache-info"; then
    cat "$work/"*.log >&2
    exit 1
  fi
done
proxy=http://127.0.0.1:15496
query() {
  local base=${1##*/}
  curl -fsS "$proxy/${base%%-*}.narinfo"
}
query "$private" > "$work/private.narinfo"
query "$public" > "$work/public.narinfo"
query "$large" > "$work/large.narinfo"
grep -F 'URL: http://127.0.0.1:15000/nar/' "$work/private.narinfo"
grep -F 'Sig: fixture-cache-1:' "$work/private.narinfo"
grep -F 'URL: http://127.0.0.1:15001/nar/' "$work/public.narinfo"
url=$(sed -n 's/^URL: //p' "$work/large.narinfo")
curl -fsS -H 'Accept-Encoding: zstd' -D "$work/headers" "$url" -o "$work/compressed"
grep -i '^content-encoding: zstd' "$work/headers"
narSize=$(sed -n 's/^NarSize: //p' "$work/large.narinfo")
wire=$(wc -c < "$work/compressed")
test "$wire" -lt "$narSize"
echo "Harmonia compressed fixture: $wire / $narSize bytes"
common=(--store "$dst" --option substituters "$proxy" --option builders "" --max-jobs 0 --no-link)
if nix build "${common[@]}" --option trusted-public-keys "" "$private" >"$work/rejected" 2>&1; then
  echo 'Unexpected unsigned import' >&2; exit 1
fi
grep -F 'not signed by any of the keys' "$work/rejected"
nix build "${common[@]}" --option trusted-public-keys "$key" --print-out-paths "$root"
nix path-info --store "$dst" --recursive "$root"
for p in "$root" "$private" "$public" "$large"; do
  cmp "$work/source$p" "$work/destination$p"
done
nix store verify --store "$dst" --option trusted-public-keys "$key" "$private"
echo 'PASS: selector4nix selected both providers; signed, compressed, byte-identical import'
