set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments
set working-directory := "../../.."

[private]
default:
    @just --list compute

# List buildable guest images without building or deploying them.
images:
    @nix eval --json .#checks.x86_64-linux.workload-images.workloads | jq -r '.[].name'

# Inspect local Incus guests (sudo), containers, services, memory and disk.
status:
    @sudo incus list local: --all-projects
    @systemctl list-units 'container@*.service' --all --no-pager
    @systemctl --user list-units --type=service --state=running,failed --no-pager
    @systemctl --failed --no-pager
    @free -h
    @df -h / /nix/store
