set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments
set working-directory := "../../.."

[private]
default:
    @just --list diagnostics

# Local system or user service failures; native pager and permissions.
failed scope="system":
    @case "$1" in system|user) systemctl "--$1" --failed ;; *) exit 2 ;; esac

# Current boot warnings, using native journal pagination.
journal:
    journalctl -b -p warning
