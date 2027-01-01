set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments
set working-directory := "../../.."

[private]
default:
    @just --list cache

# Read the private cache's public key on the server (never the secret).
key:
    @nixfiles-cache-key

# Enroll a verified public key on the client; run with Nix idle.
trust key:
    @[[ $1 =~ ^[a-zA-Z0-9._-]+:[A-Za-z0-9+/]{43}=$ ]]
    @nixfiles-cache-trust "$1"

# Show the private cache endpoints and expected outputs.
plan:
    @nix eval --json .#checks.x86_64-linux.cache-producer.plan

# Test signed imports in disposable stores after building operator-rom.
test:
    @python3 -B modules/ops/cache-delivery/test-receive-cache.py
