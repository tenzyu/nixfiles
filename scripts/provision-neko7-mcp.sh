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
if [[ -e "$target" || -L "$target" ]]; then
  echo "Refusing to overwrite $target; rotate credentials separately." >&2
  exit 1
fi

id=$(jq -er '.TunnelID | select(test("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$"))' "$credentials")
jq -e '.TunnelSecret | type == "string" and length > 0' "$credentials" >/dev/null
recipient=$(sudo "$(command -v age-keygen)" -y /var/lib/sops-nix/key.txt)
[[ $recipient == age1* ]]

# Only ciphertext enters Git; the transient bearer file is private.
token=$(mktemp)
trap 'rm -f "$token"' EXIT
openssl rand -hex 32 | tr -d '\n' > "$token"
tmp=$(mktemp "$(dirname "$target")/.mcp-tunnel.XXXXXX")
trap 'rm -f "$tmp" "$token"' EXIT
jq -n --arg id "$id" --rawfile creds "$credentials" --rawfile bearer "$token" \
  '{id:$id,tunnel_credentials:$creds,upstream_bearer:$bearer}' |
  sops encrypt --age "$recipient" --encrypted-regex '^(tunnel_credentials|upstream_bearer)$' \
    --input-type json --output-type json /dev/stdin >"$tmp"
jq -e '(.tunnel_credentials | startswith("ENC[")) and (.upstream_bearer | startswith("ENC["))' "$tmp" >/dev/null
sudo env SOPS_AGE_KEY_FILE=/var/lib/sops-nix/key.txt \
  "$(command -v sops)" decrypt --input-type json --output-type json "$tmp" >/dev/null
# Atomic, no overwrite.
ln "$tmp" "$target"
git add "$target"
printf 'Encrypted manifest staged: %s\n' "$target"
printf 'Inspect only public fields: jq "{id}" %s\n' "$target"
printf 'Retrieve the upstream bearer locally as documented. Do not share it.\n'
printf 'No commit, push, activation or DNS changes were performed.\n'
