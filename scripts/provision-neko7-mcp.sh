#!/usr/bin/env bash
set -euo pipefail
umask 077
if [[ $# != 2 || $EUID != 0 ]]; then
  echo "Usage: sudo bash scripts/provision-neko7-mcp.sh /path/to/tunnel.json DASHBOARD_UUID" >&2
  exit 2
fi
source=$1
expected=$2
dir=/var/lib/neko7-mcp-credentials
actual=$(jq -er '.TunnelID | select(type == "string" and test("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"))' "$source")
[[ "$actual" == "$expected" ]] || { echo "Tunnel UUID does not match dashboard" >&2; exit 1; }
jq -e '(.AccountTag | type == "string" and length > 0) and (.TunnelSecret | type == "string" and length > 0)' "$source" >/dev/null
if systemctl is-active --quiet neko7-mcp-tunnel; then
  echo "Stop neko7-mcp-tunnel first" >&2
  exit 1
fi
install -d -o root -g root -m 0700 "$dir"
[[ ! -L "$dir" && $(stat -c '%u:%g:%a' "$dir") == 0:0:700 ]]
tmp=$(mktemp -d "$dir/.enroll.XXXXXX")
trap 'rm -rf -- "$tmp"' EXIT
install -o root -g root -m 0400 "$source" "$tmp/tunnel.json"
if [[ ! -e "$dir/bearer" ]]; then
  if [[ -r /run/secrets/neko7-mcp-bearer ]]; then
    # Preserve an already configured Portal key during migration.
    install -o root -g root -m 0400 /run/secrets/neko7-mcp-bearer "$tmp/bearer"
  else
    openssl rand -hex 32 | tr -d '\n' > "$tmp/bearer"
    chmod 0400 "$tmp/bearer"
  fi
  grep -Eq '^[0-9a-f]{64}$' "$tmp/bearer"
  mv -T "$tmp/bearer" "$dir/bearer"
fi
[[ ! -L "$dir/bearer" && $(stat -c '%u:%g:%a' "$dir/bearer") == 0:0:400 ]]
grep -Eq '^[0-9a-f]{64}$' "$dir/bearer"
mv -T "$tmp/tunnel.json" "$dir/tunnel.json"
printf 'PASS: local credentials installed for tunnel %s; existing bearer preserved if present\n' "$actual"
