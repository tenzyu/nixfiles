set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments
set working-directory := "../../.."

[private]
default:
    @just --list splitcast

# List native user generations and the selected release.
generations:
    @bash modules/ops/cli/user-release.sh splitcast generations

# Build and initialise an absent profile before first activation.
seed:
    @bash modules/ops/cli/user-release.sh splitcast seed

# Build the locked runtime, then stop, set and reload the user manager. Leaves production stopped.
update:
    @bash modules/ops/cli/user-release.sh splitcast update

# Stop, roll back and reload. Leave production stopped.
rollback:
    @bash modules/ops/cli/user-release.sh splitcast rollback
