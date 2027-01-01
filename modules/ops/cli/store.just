set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments
set working-directory := "../../.."

[private]
default:
    @just --list store

# Read current/booted/next-boot generation identities and filesystem usage.
summary:
    readlink -e /run/current-system /run/booted-system /nix/var/nix/profiles/system
    df -h /nix/store
    nix path-info --store daemon -Sh /run/current-system

# Browse native GC roots. No removal.
roots:
    nix-store --store daemon --gc --print-roots | less

# Browse the daemon's dead-path snapshot. No removal.
dead:
    nix-store --store daemon --gc --print-dead | less

# Interactive GC. 'all' also expires iets caches, prunes old generations and deduplicates.
clean mode="gc":
    @case "$1" in gc|all) ;; *) echo 'Usage: just store clean [all]' >&2; exit 2 ;; esac
    @nix run --no-update-lock-file .#store-gc -- "$1"

# Inspect native system generations (never remove them here).
generations:
    nix-env --list-generations -p /nix/var/nix/profiles/system

# Compare the booted and active closure using upstream nvd.
diff:
    nix shell --inputs-from . nixpkgs#nvd --command nvd diff /run/booted-system /run/current-system

# Native realised runtime closure, exact NAR sizes and reference graph (no build).
closure root="/run/current-system":
    @nix path-info --store daemon --recursive --json --json-format 2 "$1"

# Choose a requisited store path and ask Nix why the running closure needs it.
why:
    @nix shell --inputs-from . nixpkgs#fzf --command bash -euo pipefail -c 'target=$(nix-store --store daemon -qR /run/current-system | fzf --no-multi); nix why-depends --store daemon /run/current-system "$target"'
