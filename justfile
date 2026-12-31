set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments

memory_snapshot := "modules/ops/desktop/memory-snapshot.py"

inspect_config := "nix run .#inspect-config --"

[private]
default:
    @just --list

# Update flake.lock using the existing GitHub CLI login; optionally select inputs.
[group('System')]
update *inputs:
    @bash modules/ops/system/update.sh "$@"

# Build the local NixOS system without activation.
[group('System')]
build evaluator="iets" *args:
    @bash modules/ops/system/os.sh build "$@"

# Switch to the built system. Add --impure for local inputs or --profile for timings.
[group('System')]
switch *args:
    @bash modules/ops/system/os.sh switch "$@"

# Build and register the next boot generation without live activation.
[group('System')]
boot evaluator="iets" *args:
    @bash modules/ops/system/os.sh boot "$@"

# Inspect the evaluated derivation/output; does not activate.
[group('System')]
plan evaluator="iets" *args:
    @bash modules/ops/system/os.sh plan "$@"

# Read the private cache's public key on the server (never the secret).
[group('Cache')]
cache-key:
    @nixfiles-cache-key

# Enroll a verified public key on the client; run with Nix idle.
[group('Cache')]
cache-trust key:
    @nixfiles-cache-trust "$1"

# List buildable guest images without building or deploying them.
[group('Compute')]
images:
    @nix eval --json .#checks.x86_64-linux.workload-images.workloads | jq -r '.[].name'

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
    @sudo -- "$(command -v python3)" {{memory_snapshot}} --audit --seconds "$1" --jay-bin "$(command -v jay || true)" --jay-display "${WAYLAND_DISPLAY:-}"

# Resolve perf from the locked nixpkgs input before sudo; requested tracepoints are required.
[group('Diagnostics')]
desktop-audit-wakeups seconds="10":
    @nix shell --inputs-from . --no-update-lock-file --no-write-lock-file nixpkgs#perf --command bash -euc 'sudo -- "$(command -v python3)" {{memory_snapshot}} --audit --wakeups "$(command -v perf)" --seconds "$1" --jay-bin "$(command -v jay || true)" --jay-display "${WAYLAND_DISPLAY:-}"' bash "$1"

# Jay-native read-only JSONL inspection; no root privileges required.
[group('Diagnostics')]
jay-audit:
    @python3 {{memory_snapshot}} --jay-only

# Observe actual UNIX protocol consumers and selected D-Bus registrations.
[group('Diagnostics')]
desktop-paths:
    @sudo -- "$(command -v python3)" {{memory_snapshot}} --paths-only

# Show the pinned T3 version and configured listener.
[group('Inspection')]
t3-info:
    @nix eval --json .#neko7-t3-runtime.info

# Check the running T3 service, local HTTP response and Codex CLI on neko7.
[group('Diagnostics')]
t3-status:
    @systemctl --user status t3code-neko7.service --no-pager
    @journalctl --user -u t3code-neko7.service -n 60 --no-pager
    @info=$(just t3-info); ss -lntp "sport = :$(jq -r .port <<< "$info")"; curl -fsS "$(jq -r .url <<< "$info")/" >/dev/null
    @command -v codex
    @codex --version

# Read the selected Jay shortcuts, modes and actions.
[group('Diagnostics')]
jay-bindings:
    @nix eval --json '.#nixosConfigurations.neko5.config.local.profiles.tenzyu.xdg.configFile."jay/config.toml".text' --apply 'text: let c = builtins.fromTOML (builtins.unsafeDiscardStringContext text); in { inherit (c) shortcuts modes actions; }'

# Optional session-bus portal method headers only; no payload or root access.
[group('Diagnostics')]
portal-audit seconds="30":
    @timeout "$1" dbus-monitor --session --profile "type='method_call',path_namespace='/org/freedesktop/portal/desktop'" || test "$?" -eq 124

# Native realised runtime closure, exact NAR sizes and reference graph (no build).
[group('Diagnostics')]
closure-audit root="/run/current-system":
    @nix path-info --store daemon --recursive --json --json-format 2 "$1"

# Build a flake output without activation or a result link. Print its store path.
[group('System')]
realise output:
    @nix build --no-link --print-out-paths ".#$1"

# Test signed imports in disposable stores after building operator-rom.
[group('Checks')]
check-cache:
    @python3 -B modules/ops/cache-delivery/test-receive-cache.py

# Show the private cache endpoints and expected outputs.
[group('Cache')]
cache-plan:
    @nix eval --json .#checks.x86_64-linux.cache-producer.plan

[private]
_git-flake:
    @files=$(git ls-files --others --exclude-standard); \
    if [[ -n "$files" ]]; then \
        printf 'Git flakes exclude untracked files. Review and stage intended inputs:\n%s\n' "$files" >&2; \
        exit 1; \
    fi

# Run validation or a named check, including a framework suite.
[group('Checks')]
check name="validation": _git-flake
    @status=0; \
    nix build --keep-going --no-link --print-out-paths --option allow-import-from-derivation false ".#checks.x86_64-linux.$1" || status=$?; \
    if [[ "$status" -ne 0 ]]; then \
        nix log ".#checks.x86_64-linux.$1" | tail -n 40 >&2 || true; \
        exit "$status"; \
    fi

# Run validation or a named check with full build logs.
[group('Checks')]
check-verbose name="validation": _git-flake
    @nix build -L --keep-going --no-link --print-out-paths --option allow-import-from-derivation false ".#checks.x86_64-linux.$1"

# Evaluate individual checks with the installed iets client in a bounded scope.
[group('Checks')]
eval-checks: _git-flake
    @systemd-run --user --scope -q -p MemoryHigh=13G -p MemoryMax=15G -p MemorySwapMax=0 bash modules/ops/ci-selection/eval-checks.sh

# Run all flake checks, including integration tests.
[group('Checks')]
check-all: _git-flake
    @nix flake check -L --keep-going

# Show public tier placement, signed cache profiles and discovered workloads.
[group('Checks')]
relay-manifest: _git-flake
    @nix eval --json --option allow-import-from-derivation false .#checks.x86_64-linux.validation.relayManifest | jq .

# Test CI selection against disposable merge commits and push ranges.
[group('Checks')]
check-ci:
    @python3 -B modules/ops/ci-selection/test_plan.py

# Show the revision under review and any local edits.
[group('Inspection')]
revision:
    @git rev-parse HEAD
    @git status --short

# List configured hosts.
[group('Inspection')]
hosts:
    @nix eval --json .#nixosConfigurations --apply builtins.attrNames | jq -r '.[]'

# Show live evaluated cross-layer contracts (compute, kernelTarget, and local.ai.*).
[group('Inspection')]
contracts:
    @nix eval --no-update-lock-file --json .#debug --apply 'd: let f = d.config.flake; in { kernelTarget = d.config.local.kernelTarget; compute = { inherit (d.config.local.compute) host identity; endpoints = builtins.mapAttrs (_: e: e.url) d.config.local.compute.network.endpoints; }; ai = builtins.mapAttrs (_: h: builtins.mapAttrs (_: p: { inherit (p.local.ai) capabilities; proxies = builtins.mapAttrs (_: x: { inherit (x) unitName url apiFamily upstreamUrl; }) p.local.ai.proxies; clients = builtins.mapAttrs (_: c: { inherit (c) enable guidePath; }) p.local.ai.clients; }) h.config.local.profiles) f.nixosConfigurations; }' | jq .

# Inspect or Hillclimb package layers using layers.toml (pass --next, --html OUT, --check).
[group('Inspection')]
layers *args:
    #!/usr/bin/env bash
    set -euo pipefail
    tmp=$(mktemp -d)
    trap 'rm -rf "$tmp"' EXIT
    graphify-index >/dev/null 2>&1 || true
    gfile=$(python3 -c 'import pathlib; c=sorted(pathlib.Path.home().joinpath(".cache/graphify").glob("*/graph.json"), key=lambda p: p.stat().st_mtime, reverse=True); print(c[0] if c else "")')
    harness layers nix-edges --root . -o "$tmp/nix-edges.json"
    if [[ -n "$gfile" ]]; then
      harness layers --graph "$gfile" --extra-edges "$tmp/nix-edges.json" --layers layers.toml "$@"
    else
      harness layers --extra-edges "$tmp/nix-edges.json" --layers layers.toml "$@"
    fi

# Read an evaluated NixOS value. Strings print without JSON quotes.
[group('Inspection')]
value host option:
    @nix eval --json ".#nixosConfigurations.$1.config.$2" | jq -r .

# Find the active definitions of a NixOS option.
[group('Inspection')]
origins host option:
    @nix eval --json ".#nixosConfigurations.$1.options.$2.definitionsWithLocations" --apply 'map (d: d.file)' | jq -r '.[]'

# Read evaluated feature data or the origins of a selection.
[group('LLM & code review')]
feature-data path="features":
    @nix eval --no-update-lock-file --json ".#featureInventory.$1"

# Show feature selections, registrations, checks, claims and reference candidates.
[group('LLM & code review')]
impact feature:
    @{{inspect_config}} impact "$@"

# Explore all checkout files or trace a feature to definitions, inputs and state.
[group('LLM & code review')]
graph feature="":
    #!/usr/bin/env bash
    set -euo pipefail
    tool=$(nix build --no-link --print-out-paths .#feature-graph)
    file=$({{inspect_config}} graph "${1:-}")
    "$tool/bin/graphify" export html --graph "$file" >&2
    test -s "${file%.json}.html"
    echo "${file%.json}.html"

# Compare evaluated configurations at Git revisions or WORKTREE.
[group('LLM & code review')]
diff-config base="HEAD" target="WORKTREE":
    @{{inspect_config}} diff-config "$@"

# Report references and storage claims before or after retirement. Never delete.
[group('LLM & code review')]
retire feature base="":
    @{{inspect_config}} retire "$@"

# Resolve one installable without building or importing it.
[group('System')]
remote-plan installable output="out":
    @bash modules/ops/system/remote-realise.sh --plan "$1" "$2"

# Build, measure and verify the neko5 kernel. Run `just kernel` for help.
[group('System')]
mod kernel 'modules/ops/kernel/justfile'

# Search across host, user, scope, feature; jump to local definitions.
[group('Inspection')]
features:
    @nix run --no-update-lock-file .#feature-browser

# Inspect the actual flake with the upstream Nix TUI (no activation).
[group('Inspection')]
inspect:
    nix shell --inputs-from . nixpkgs#nix-inspect --command nix-inspect -p "$PWD"

# Inspect focused/deferred check membership from the actual Nix check graph.
[group('Checks')]
validation-plan: _git-flake
    nix eval --json .#checks.x86_64-linux.validation.plan | jq .

# Whole-DAG remote realisation with cache-first runtime import (no activation).
[group('System')]
remote-realise installable output="out":
    bash modules/ops/system/remote-realise.sh "$1" "$2"

# Show system state owners, retained generations and unclaimed disk usage.
[group('Store')]
persist:
    @sudo /run/current-system/sw/bin/persist

# Remove one unclaimed /persist path after an interactive confirmation.
[group('Store')]
persist-clean path:
    @sudo /run/current-system/sw/bin/persist --remove "$1"

# Read current/booted/next-boot generation identities and filesystem usage.
[group('Store')]
store-summary:
    readlink -e /run/current-system /run/booted-system /nix/var/nix/profiles/system
    df -h /nix/store
    nix path-info --store daemon -Sh /run/current-system

# Browse native GC roots. No removal.
[group('Store')]
store-roots:
    nix-store --store daemon --gc --print-roots | less

# Browse the daemon's dead-path snapshot. No removal.
[group('Store')]
store-dead:
    nix-store --store daemon --gc --print-dead | less

# Interactive GC. 'all' also expires iets caches, prunes old generations and deduplicates.
[group('Store')]
store-clean mode="gc":
    @case "$1" in gc|all) ;; *) echo 'Usage: just store-clean [all]' >&2; exit 2 ;; esac
    @nix run --no-update-lock-file .#store-gc -- "$1"

# Inspect native system generations (never remove them here).
[group('Store')]
generations:
    nix-env --list-generations -p /nix/var/nix/profiles/system

# Compare the booted and active closure using upstream nvd.
[group('Store')]
generation-diff:
    nix shell --inputs-from . nixpkgs#nvd --command nvd diff /run/booted-system /run/current-system

# Choose a requisited store path and ask Nix why the running closure needs it.
[group('Store')]
closure-why:
    @nix shell --inputs-from . nixpkgs#fzf --command bash -euo pipefail -c 'target=$(nix-store --store daemon -qR /run/current-system | fzf --no-multi); nix why-depends --store daemon /run/current-system "$target"'

# Local system service failures; native pager and permissions.
[group('Diagnostics')]
failed-services:
    systemctl --failed

# Local user service failures.
[group('Diagnostics')]
failed-user-services:
    systemctl --user --failed

# Current boot warnings, using native journal pagination.
[group('Diagnostics')]
journal:
    journalctl -b -p warning
