set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments
set working-directory := "../../.."

[private]
default:
    @just --list minecraft

# Read the managed server state.
status:
    @game status minecraft

# Inspect the lock, guard and manager jobs before recovery.
diagnose:
    @game diagnose minecraft

# Publish an offline backup through the managed operator.
backup:
    @game backup minecraft

# Follow the guest journal.
logs:
    @game logs minecraft

# Start the guest server under the lifecycle lock.
start:
    @game start minecraft

# Stop the guest server under the lifecycle lock.
stop:
    @game stop minecraft

# Restart the guest server under the lifecycle lock.
restart:
    @game restart minecraft

# Attach to the managed server console.
console:
    @game console minecraft

# Show the guest Tailnet address.
ip:
    @game ip minecraft

# Send one console command.
send command:
    @game send minecraft "$@"

# Run an authorized guest command.
exec +command:
    @game exec minecraft "$@"

# Seed an absent root profile before first host activation.
seed:
    @bash modules/ops/cli/minecraft-release.sh seed

# List the root-owned container generations.
generations:
    @sudo nix-env --profile /nix/var/nix/profiles/per-container/neko7-mc/system --list-generations

# Change the container generation after a clean diagnosis. Pass --backup-verified after inspection.
deploy confirmation:
    @[[ $1 == --backup-verified ]]
    @bash modules/ops/cli/minecraft-release.sh deploy

# Revert software under the same lock after reviewing save compatibility.
rollback confirmation:
    @[[ $1 == --backup-verified ]]
    @bash modules/ops/cli/minecraft-release.sh rollback
