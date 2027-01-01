set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments
set working-directory := "../../.."

[private]
default:
    @just --list lock

# Update flake.lock using the existing GitHub CLI login; omit inputs to refresh every pin.
update *inputs:
    @for input in "$@"; do [[ -n $input && $input != -* && $input != *[[:space:]]* ]] || exit 2; done
    @bash modules/ops/system/update.sh "$@"

# Refresh locked Catppuccin snapshots after updating its pin. Review before staging.
refresh-theme:
    @bash modules/features/catppuccin/_catppuccin/refresh.sh
