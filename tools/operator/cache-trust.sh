# Enrollment only; the active NixOS generation supplies all configuration.
# The public key must come from an authenticated server console or SSH.
set -euo pipefail
render_only=false
if [[ ${1:-} == --render ]]; then render_only=true; shift; fi
(( $# == 1 )) || { echo 'Usage: nixfiles-cache-trust [--render] PUBLIC_KEY' >&2; exit 2; }
key=$1
[[ $key == "$key_name:"* && ${key#*:} =~ ^[A-Za-z0-9+/]{43}=$ ]] || {
  echo "Expected the $key_name Ed25519 public key." >&2; exit 2;
}
# An optional static include also permits rollback to a generation without
# this file: the public pin survives, and native public caches still work.
record=$(printf '%s\n' "!include $cache_config" "extra-trusted-public-keys = $key")
if "$render_only"; then printf '%s\n' "$record"; exit 0; fi
grep -Fxq "!include $enrollment" /etc/nix/nix.conf || {
  echo 'Activate the nix-cache-client generation first.' >&2; exit 1;
}
curl -fsS --connect-timeout 4 --max-time 8 "${server_url}nix-cache-info" >/dev/null
# Explicit operator action; run only with no active Nix builds.
sudo -- "$root_bash" -s -- "$enrollment" "$record" "$lock_command" <<'ROOT'
set -euo pipefail
pin=$1
dir=$(dirname -- "$pin")
install -d -m 0755 -o root -g root "$dir"
exec {lock}<"$dir"
"$3" -x "$lock"
mapfile -t desired <<< "$2"
for previous in "$pin" "$pin.disabled"; do
  [[ -e $previous || -L $previous ]] || continue
  [[ -f $previous && ! -L $previous ]] || { echo 'Not a regular cache enrollment file.' >&2; exit 1; }
  mapfile -t existing < "$previous"
  if (( ${#existing[@]} != 2 )) || [[ ${existing[1]:-} != "${desired[1]}" ]] ||
     [[ ${existing[0]:-} != "${desired[0]}" && ${existing[0]:-} != 'extra-substituters = '* ]]; then
    echo 'An existing cache pin differs or is unrecognized; refusing replacement.' >&2
    exit 1
  fi
done
tmp=$(mktemp "$dir/.nix.conf.XXXXXX")
trap 'rm -f -- "$tmp"' EXIT
printf '%s\n' "$2" > "$tmp"
chmod 0644 "$tmp"
mv -T "$tmp" "$pin"
ROOT
sudo systemctl start selector4nix.service
curl -fsS --retry 3 --retry-connrefused --max-time 3 "${proxy_url}nix-cache-info"
sudo systemctl restart nix-daemon.service
echo 'Cache enrolled. Nix signature verification remains enabled.'
