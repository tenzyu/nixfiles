set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments

[private]
default:
    @just --list

# Update flake.lock using the existing GitHub CLI login; optionally select inputs.
[group('System')]
update *inputs:
    @bash tools/operator/update.sh "$@"

# Build the local NixOS system without activation.
[group('System')]
build evaluator="iets":
    @bash tools/operator/os.sh build "$1"

# Build and switch to the exact realised system.
[group('System')]
switch *args:
    @bash tools/operator/os.sh switch "$@"

# Build and register the next boot generation without live activation.
[group('System')]
boot evaluator="iets":
    @bash tools/operator/os.sh boot "$1"

# Inspect the evaluated derivation/output; does not activate.
[group('System')]
plan evaluator="iets":
    @bash tools/operator/os.sh plan "$1"

# Read the private cache's public key on the server (never the secret).
[group('Cache')]
cache-key:
    @nixfiles-cache-key

# Enroll a verified public key on the client; run with Nix idle.
[group('Cache')]
cache-trust key:
    @nixfiles-cache-trust "$1"

# Discover immutable workload image outputs; does not build or deploy.
[group('Compute')]
images:
    @nix eval --json .#packages.x86_64-linux --apply builtins.attrNames | jq -r '.[] | select(startswith("neko7-") and endswith("-image")) | sub("^neko7-"; "") | sub("-image$"; "")'

# Native inventory across operator and lab projects.
[group('Compute')]
instances:
    sudo incus list local: --all-projects

# A read-only view of native managers, no persisted inventory.
[group('Compute')]
status:
    @sudo incus list local: --all-projects
    @systemctl list-units 'container@*.service' --all --no-pager
    @systemctl --user list-units --type=service --state=running,failed --no-pager
    @systemctl --failed --no-pager
    @free -h
    @df -h / /nix/store

# Ephemeral agent instances use the enrolled restricted remote directly.
[group('Compute')]
lab name image="images:debian/13":
    incus launch "$2" "lab:$1" --ephemeral

# Stopping an ephemeral instance deletes it; export evidence first.
[group('Compute')]
lab-stop name:
    incus stop "lab:$1"

# Read-only, full-system PSS and interval activity. JSON to stdout.
[group('Diagnostics')]
desktop-audit seconds="10":
    @sudo -- "$(command -v python3)" scripts/desktop/memory-snapshot.py --audit --seconds "$1" --jay-bin "$(command -v jay || true)" --jay-display "${WAYLAND_DISPLAY:-}"

# Resolve perf from the locked nixpkgs input before sudo; requested tracepoints are required.
[group('Diagnostics')]
desktop-audit-wakeups seconds="10":
    @nix shell --inputs-from . --no-update-lock-file --no-write-lock-file nixpkgs#perf --command bash -euc 'sudo -- "$(command -v python3)" scripts/desktop/memory-snapshot.py --audit --wakeups "$(command -v perf)" --seconds "$1" --jay-bin "$(command -v jay || true)" --jay-display "${WAYLAND_DISPLAY:-}"' bash "$1"

# Jay-native read-only JSONL inspection; no root privileges required.
[group('Diagnostics')]
jay-audit:
    @python3 scripts/desktop/memory-snapshot.py --jay-only

# Observe actual UNIX protocol consumers and selected D-Bus registrations.
[group('Diagnostics')]
desktop-paths:
    @sudo -- "$(command -v python3)" scripts/desktop/memory-snapshot.py --paths-only

# Optional session-bus portal method headers only; no payload or root access.
[group('Diagnostics')]
portal-audit seconds="30":
    @timeout "$1" dbus-monitor --session --profile "type='method_call',path_namespace='/org/freedesktop/portal/desktop'" || test "$?" -eq 124

# Native realised runtime closure, exact NAR sizes and reference graph (no build).
[group('Diagnostics')]
closure-audit root="/run/current-system":
    @nix path-info --store daemon --recursive --json --json-format 2 "$1"

# Build, measure and verify the neko5 kernel. Run `just kernel` for help.
[group('System')]
mod kernel 'scripts/kernel/justfile'
