set -euo pipefail
port=$(nix eval --json -f scripts/kernel/cache.nix notifyPort)
if address=$(tailscale ip -4 neko7) &&
    [[ $address =~ ^100\.(6[4-9]|[7-9][0-9]|1[01][0-9]|12[0-7])\.[0-9]+\.[0-9]+$ ]] &&
    status=$(curl --noproxy '*' --silent --show-error --max-time 10 --output /dev/null \
        --write-out '%{http_code}' --data '' "http://$address:$port/main") &&
    [[ $status == 202 ]]; then
    exit 0
fi
echo "::warning::neko7 notification failed (HTTP ${status:-unreachable}). Check tailnet access and run just kernel-notify on neko7. Boot also queues main."
