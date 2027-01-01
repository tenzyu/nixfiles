set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments
set working-directory := "../../.."

[private]
default:
    @just --list configured

# Show keys and store paths in profile order. Example: just configured list neko7 tenzyu.
list host user:
    @for name in "$@"; do [[ $name =~ ^[a-zA-Z0-9_-]+$ ]] || exit 2; done
    @nix eval --no-update-lock-file --no-write-lock-file --json ".#configured.$1.$2.entries" \
      --apply 'map (entry: [entry.key entry.package.outPath])' | jq -r '.[] | @tsv'

# Run a named package without activation. Example: just configured run neko7 tenzyu git --version.
run host user key *args:
    @for name in "$1" "$2"; do [[ $name =~ ^[a-zA-Z0-9_-]+$ ]] || exit 2; done
    @[[ $3 =~ ^[a-zA-Z0-9_+?=.-]+$ ]] || exit 2
    @exec nix run --no-update-lock-file --no-write-lock-file ".#configured.$1.$2.packages.\"$3\"" -- "${@:4}"
