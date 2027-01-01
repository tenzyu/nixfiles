set -euo pipefail
identity=$(just cache plan | jq -ec .producer)
host=$(jq -er .host <<< "$identity")
key_name=$(jq -er .keyName <<< "$identity")
[[ $(uname -n) == "$host" && $# == 2 && -n $1 && -n $2 ]] || {
    echo "Run just kernel connect CLIENT_ID AUDIENCE on $host" >&2
    exit 2
}
repo=tenzyu/nixfiles
gh auth status --hostname github.com >/dev/null
pin=$(nixfiles-cache-key)
[[ $pin =~ ^"$key_name":[A-Za-z0-9+/]{43}=$ ]] || {
    echo "Unexpected Harmonia public key" >&2
    exit 1
}
set_variable() {
    gh variable set "$1" --repo "$repo" --env nix-cache-production --body "$2"
}
set_variable NEKO7_CACHE_KEY "$pin"
set_variable TS_CLIENT_ID "$1"
set_variable TS_AUDIENCE "$2"
echo "Public settings registered. After activating $host, run private-relay.yml on main."
