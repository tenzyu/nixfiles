set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments
set working-directory := "../../.."

[private]
default:
    @just --list desktop

memory_snapshot := "modules/ops/desktop/memory-snapshot.py"

# Read-only, full-system PSS and interval activity. JSON to stdout.
audit seconds="10":
    @[[ $1 =~ ^[1-9][0-9]{0,2}$ && $1 -le 300 ]]
    @sudo -- "$(command -v python3)" {{memory_snapshot}} --audit --seconds "$1" --jay-bin "$(command -v jay || true)" --jay-display "${WAYLAND_DISPLAY:-}"

# Resolve perf from the locked nixpkgs input before sudo; requested tracepoints are required.
wakeups seconds="10":
    @[[ $1 =~ ^[1-9][0-9]{0,2}$ && $1 -le 300 ]]
    @nix shell --inputs-from . --no-update-lock-file --no-write-lock-file nixpkgs#perf --command bash -euc 'sudo -- "$(command -v python3)" {{memory_snapshot}} --audit --wakeups "$(command -v perf)" --seconds "$1" --jay-bin "$(command -v jay || true)" --jay-display "${WAYLAND_DISPLAY:-}"' bash "$1"

# Observe actual UNIX protocol consumers and selected D-Bus registrations.
paths:
    @sudo -- "$(command -v python3)" {{memory_snapshot}} --paths-only

# Jay-native read-only JSONL inspection; no root privileges required.
jay:
    @python3 {{memory_snapshot}} --jay-only

# Read the selected Jay shortcuts, modes and actions.
bindings:
    @nix eval --json '.#nixosConfigurations.neko5.config.local.profiles.tenzyu.xdg.configFile."jay/config.toml".text' --apply 'text: let c = builtins.fromTOML (builtins.unsafeDiscardStringContext text); in { inherit (c) shortcuts modes actions; }'

# Optional session-bus portal method headers only; no payload or root access.
portal seconds="30":
    @[[ $1 =~ ^[1-9][0-9]{0,2}$ && $1 -le 300 ]]
    @timeout "$1" dbus-monitor --session --profile "type='method_call',path_namespace='/org/freedesktop/portal/desktop'" || test "$?" -eq 124

# Capture a single unprivileged memory snapshot.
snapshot:
    @python3 {{memory_snapshot}}
