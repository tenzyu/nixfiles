set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments
set working-directory := "../../.."

[private]
default:
    @just --list t3

# Show the pinned T3 version and configured listener.
info:
    @nix eval --no-update-lock-file --no-write-lock-file --json .#neko7-t3-runtime.info

# Check the running T3 service, local HTTP response and Codex CLI on neko7.
status:
    @just t3 generations
    @journalctl --user -u t3code-neko7.service -n 60 --no-pager
    @systemctl --user status t3code-neko7.service --no-pager
    @info=$(just t3 info); ss -lntp "sport = :$(jq -r .port <<< "$info")"; curl -fsS "$(jq -r .url <<< "$info")/" >/dev/null
    @command -v codex
    @codex --version

# List native user generations and the selected release.
generations:
    @bash modules/ops/cli/user-release.sh t3 generations

# Build and initialise an absent profile before first activation.
seed:
    @bash modules/ops/cli/user-release.sh t3 seed

# Build the locked runtime, then stop, set and start T3.
update:
    @bash modules/ops/cli/user-release.sh t3 update

# Select the previous generation and restart T3. Database recovery is separate.
rollback:
    @bash modules/ops/cli/user-release.sh t3 rollback

# Build the pinned runtime without changing the profile.
build:
    @just realise neko7-t3-runtime

# Stop T3 before recovering application state.
stop:
    @systemctl --user stop t3code-neko7.service

# Start the selected T3 generation after recovery.
start:
    @systemctl --user start t3code-neko7.service
