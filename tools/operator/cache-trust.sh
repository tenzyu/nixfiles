# Explicit enrollment. The argument must be obtained from the authenticated
# server console/SSH session, never from an unsigned HTTP endpoint.
set -euo pipefail
(( $# == 1 )) || { echo 'Usage: just cache-trust PUBLIC_KEY' >&2; exit 2; }
key=$1
[[ $key =~ ^neko7-cache-1:[A-Za-z0-9+/]{43}=$ ]] || {
  echo 'Expected the neko7-cache-1 Ed25519 public key.' >&2; exit 2;
}
grep -Fxq '!include /var/lib/nix-cache-client/nix.conf' /etc/nix/nix.conf || {
  echo 'Activate the nix-cache-client generation first.' >&2; exit 1;
}
# Do not enroll an endpoint that is not reachable yet.
curl -fsS --connect-timeout 4 --max-time 8 http://neko7:5000/nix-cache-info >/dev/null
# Explicit operator action; run only with no active Nix builds.
sudo -- bash -s -- "$key" <<'ROOT'
set -euo pipefail
dir=/var/lib/nix-cache-client
install -d -m 0755 -o root -g root "$dir"
tmp=$(mktemp "$dir/.nix.conf.XXXXXX")
trap 'rm -f -- "$tmp"' EXIT
printf '%s\n' 'extra-substituters = http://127.0.0.1:5496/?priority=10 http://neko7:5000/?priority=90' \
  "extra-trusted-public-keys = $1" > "$tmp"
chmod 0644 "$tmp"
if [[ -e $dir/nix.conf ]] && ! cmp -s "$tmp" "$dir/nix.conf"; then
  echo 'An existing cache pin differs; refusing implicit key rotation.' >&2
  exit 1
fi
mv -T "$tmp" "$dir/nix.conf"
ROOT
sudo systemctl start selector4nix.service
curl -fsS --retry 3 --retry-connrefused --max-time 3 http://127.0.0.1:5496/nix-cache-info
# Daemon settings are loaded on startup. This command is not called by a build.
sudo systemctl restart nix-daemon.service
echo 'Cache enrolled. Nix signature verification remains enabled.'
