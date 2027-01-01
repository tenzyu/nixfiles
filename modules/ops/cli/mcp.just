set shell := ["bash", "-euo", "pipefail", "-c"]
set positional-arguments
set working-directory := "../../.."

[private]
default:
    @just --list mcp

# Check the tunnel, listener and recent journal on neko7.
status:
    @[[ $(hostname -s) == neko7 ]]
    @sudo ss -lntp 'sport = :18788'
    @sudo journalctl -u neko7-mcp-tunnel -n 30 --no-pager
    @systemctl status neko7-mcp neko7-mcp-tunnel --no-pager

# Report cgroup resource limits, pressure and service restarts.
resources:
    @systemctl show system-neko7mcp.slice -p TasksCurrent,TasksMax,MemoryCurrent,MemoryMax
    @systemctl show neko7-mcp.service -p MainPID,ControlGroup,NRestarts
    @sudo cat /sys/fs/cgroup/system.slice/system-neko7mcp.slice/neko7-mcp.service/{memory.events,pids.events,cpu.stat,io.pressure,memory.pressure}

# Enroll a reviewed tunnel file on neko7 with explicit authorization.
provision file uuid:
    @[[ -f $1 && $2 =~ ^[[:xdigit:]]{8}(-[[:xdigit:]]{4}){3}-[[:xdigit:]]{12}$ ]]
    @[[ $(hostname -s) == neko7 ]]
    @nix shell --inputs-from . --no-update-lock-file --no-write-lock-file nixpkgs#jq nixpkgs#openssl -c bash -c 'sudo env PATH="$PATH" bash modules/features/neko7-mcp/_neko7-mcp/provision.sh "$1" "$2"' _ "$1" "$2"

# One-time enrollment on neko7. Pass --allocate-100GiB after approval and checking 150 GiB free.
storage confirmation:
    @[[ $1 == --allocate-100GiB ]]
    @[[ $(hostname -s) == neko7 ]]
    @nix shell --inputs-from . --no-update-lock-file --no-write-lock-file nixpkgs#e2fsprogs nixpkgs#rsync nixpkgs#util-linux nixpkgs#procps -c bash -c 'sudo env PATH="$PATH" bash modules/features/neko7-mcp/_neko7-mcp/provision-storage.sh --allocate-100GiB'

# Run the private lifecycle probe with the host credential file.
probe output:
    @[[ $1 == /* && ! -e $1 && ! -L $1 ]]
    @[[ $(hostname -s) == neko7 ]]
    @sudo nix shell --inputs-from . --no-update-lock-file --no-write-lock-file nixpkgs#python3 -c python3 modules/features/neko7-mcp/_neko7-mcp/test-neko7-mcp-lifecycle.py --endpoint http://10.254.0.1:18788/mcp --bearer-file /var/lib/neko7-mcp-credentials/bearer --count 100 --parallel 4 --output "$1"
