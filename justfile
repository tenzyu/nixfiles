# Operator convenience only. Incus and Nix own state, not this file.
set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments

default:
    @just --list

# Update flake.lock using the existing GitHub CLI login; optionally select inputs.
update *inputs:
    @bash tools/operator/update.sh "$@"

# Build the local NixOS system without activation.
build evaluator="iets":
    @bash tools/operator/os.sh build "$1"

# Build and switch to the exact realised system.
switch *args:
    @bash tools/operator/os.sh switch "$@"

# Build and register the next boot generation without live activation.
boot evaluator="iets":
    @bash tools/operator/os.sh boot "$1"

# Inspect the evaluated derivation/output; does not activate.
plan evaluator="iets":
    @bash tools/operator/os.sh plan "$1"

# Read the private cache's public key on the server (never the secret).
cache-key:
    @nixfiles-cache-key

# Enroll a verified public key on the client; run with Nix idle.
cache-trust key:
    @nixfiles-cache-trust "$1"

# Discover immutable workload image outputs; does not build or deploy.
images:
    @nix eval --json .#packages.x86_64-linux --apply builtins.attrNames | jq -r '.[] | select(startswith("neko7-") and endswith("-image")) | sub("^neko7-"; "") | sub("-image$"; "")'

# Native inventory across operator and lab projects.
instances:
    sudo incus list local: --all-projects

# A read-only view of native managers, no persisted inventory.
status:
    @sudo incus list local: --all-projects
    @systemctl list-units 'container@*.service' --all --no-pager
    @systemctl --user list-units --type=service --state=running,failed --no-pager
    @systemctl --failed --no-pager
    @free -h
    @df -h / /nix/store

# Ephemeral agent instances use the enrolled restricted remote directly.
lab name image="images:debian/13":
    incus launch "$2" "lab:$1" --ephemeral

# Stopping an ephemeral instance deletes it; export evidence first.
lab-stop name:
    incus stop "lab:$1"

# Read-only, full-system PSS and interval activity. JSON to stdout.
desktop-audit seconds="10":
    @sudo -- "$(command -v python3)" scripts/desktop/memory-snapshot.py --audit --seconds "$1" --jay-bin "$(command -v jay || true)" --jay-display "${WAYLAND_DISPLAY:-}"

# Resolve perf from the locked nixpkgs input before sudo; requested tracepoints are required.
desktop-audit-wakeups seconds="10":
    @nix shell --inputs-from . --no-update-lock-file --no-write-lock-file nixpkgs#perf --command bash -euc 'sudo -- "$(command -v python3)" scripts/desktop/memory-snapshot.py --audit --wakeups "$(command -v perf)" --seconds "$1" --jay-bin "$(command -v jay || true)" --jay-display "${WAYLAND_DISPLAY:-}"' bash "$1"

# Jay-native read-only JSONL inspection; no root privileges required.
jay-audit:
    @python3 scripts/desktop/memory-snapshot.py --jay-only

# Observe actual UNIX protocol consumers and selected D-Bus registrations.
desktop-paths:
    @sudo -- "$(command -v python3)" scripts/desktop/memory-snapshot.py --paths-only

# Optional session-bus portal method headers only; no payload or root access.
portal-audit seconds="30":
    @timeout "$1" dbus-monitor --session --profile "type='method_call',path_namespace='/org/freedesktop/portal/desktop'" || test "$?" -eq 124

# Native realised runtime closure, exact NAR sizes and reference graph (no build).
closure-audit root="/run/current-system":
    @nix path-info --store daemon --recursive --json --json-format 2 "$1"

# On neko7, build the selected kernel and initrd. Switch selects the same profile automatically.
kernel:
    @bash scripts/kernel/build.sh

# Incremental local Kbuild using the signed object cache if available.
kernel-lab target="sched":
    @bash scripts/kernel/build.sh "$1"

kernel-bench:
    @bash scripts/kernel/build.sh bench

# Full isolated Kbuild from its own seed, with a traced repeat on misses.
kernel-warm:
    @bash scripts/kernel/warm.sh

# Profile warm Kbuild and verify a one-symbol rebuild against an empty output tree.
kernel-incremental:
    @bash scripts/kernel/warm.sh incremental

# Capture the running hardware and module set locally.
kernel-inventory:
    @python3 scripts/kernel/inventory.py

# Compare cold and inherited Kbuild objects in separate derivations on neko7.
kernel-probe:
    @nix build --impure --no-link --print-out-paths --max-jobs 1 --expr 'import ./scripts/kernel/probe.nix'

# Record a private snapshot of the running kernel.
kernel-scan:
    @python3 -B scripts/kernel/scan.py

# Review observation changes without editing the manifest.
kernel-plan +reports:
    @python3 -B scripts/kernel/proposal.py plan "$@"

# Union reviewed observations into the tracked kernel input.
kernel-merge +reports:
    @python3 -B scripts/kernel/proposal.py merge "$@"

# Resolve the exact candidate and show the upstream-to-hardware config diff.
kernel-config *args:
    @python3 -B scripts/kernel/proposal.py config "$@"

# Measure the marginal cost of each protected group using only Kconfig.
kernel-cost:
    @cat "$(nix build --impure --no-link --print-out-paths --max-jobs 1 --expr 'import ./scripts/kernel/cost.nix')"

# Compare two scans against the selected boot output.
kernel-verify before after:
    @systemctl is-active iwd.service
    @python3 -B scripts/kernel/proposal.py verify "$@"

# Hold a temporary latency request until interrupted, then restore the service.
kernel-latency us:
    @sudo -- python3 -I scripts/kernel/latency.py "$1"

# Enrol the public Harmonia pin and OIDC identifiers in the production environment.
kernel-connect client_id audience:
    @bash scripts/ci/connect-kernel.sh "$1" "$2"

# Queue the latest main on neko7, even during a build.
kernel-notify:
    @sudo systemctl start neko5-kernel-notify.service
