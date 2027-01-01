set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments
set working-directory := "../../.."

[private]
default:
    @just --list persist

# Show system state owners, retained generations and unclaimed disk usage.
report:
    @sudo /run/current-system/sw/bin/persist

# Remove one unclaimed /persist path after an interactive confirmation.
clean path:
    @[[ $1 == /persist/* && $1 != /persist/ && /$1/ != */../* ]]
    @sudo /run/current-system/sw/bin/persist --remove "$1"
