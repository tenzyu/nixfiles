#!/usr/bin/env bash
set -euo pipefail
umask 077

if [[ $# != 1 ]]; then
  echo "Usage: bash scripts/provision-neko7-mcp.sh /absolute/path/to/tunnel-uuid.json" >&2
  exit 2
fi
credentials=$(realpath "$1")
test -r "$credentials"
cd "$(git rev-parse --show-toplevel)"
target=modules/00-hosts/neko7/mcp-tunnel.json
if [[ -e "$target" ]]; then
  echo "Refusing to overwrite $target; rotate credentials separately." >&2
  exit 1
fi

id=$(jq -er '.TunnelID | select(test("^[0-9a-fA-F-]{36}$"))' "$credentials")
jq -e '.TunnelSecret | type == "string" and length > 0' "$credentials" >/dev/null
read -rp 'MCP hostname (without https:// or /mcp): ' hostname
read -rp 'Cloudflare Access team name (without .cloudflareaccess.com): ' team
read -rp 'Access application AUD: ' audience
[[ $hostname =~ ^[a-zA-Z0-9-]+(\.[a-zA-Z0-9-]+)+$ ]]
[[ $team =~ ^[a-zA-Z0-9-]+$ ]]
[[ $audience =~ ^[a-fA-F0-9]{64}$ ]]
recipient=$(sudo "$(command -v age-keygen)" -y /var/lib/sops-nix/key.txt)
[[ $recipient == age1* ]]

tmp=$(mktemp "$(dirname "$target")/.mcp-tunnel.XXXXXX")
trap 'rm -f "$tmp"' EXIT
jq -n --arg id "$id" --arg hostname "$hostname" --arg team "$team" \
  --arg audience "$audience" --rawfile creds "$credentials" \
  '{id:$id,hostname:$hostname,teamName:$team,audience:$audience,tunnel_credentials:$creds}' |
  sops encrypt --age "$recipient" --encrypted-regex '^tunnel_credentials$' \
    --input-type json --output-type json /dev/stdin >"$tmp"
jq -e '.tunnel_credentials | startswith("ENC[")' "$tmp" >/dev/null
sudo env SOPS_AGE_KEY_FILE=/var/lib/sops-nix/key.txt \
  "$(command -v sops)" decrypt --input-type json --output-type json "$tmp" >/dev/null
mv "$tmp" "$target"
git add "$target"
printf 'Encrypted manifest staged: %s\n' "$target"
printf 'Inspect only public fields: jq "{id,hostname,teamName,audience}" %s\n' "$target"
printf 'No commit, push, activation or DNS changes were performed.\n'
