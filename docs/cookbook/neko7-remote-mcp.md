# neko7 remote MCP (draft, local acceptance only)

This candidate is deliberately not enabled at boot. Do not start the tunnel
or expose the route until the security and resource acceptance tests pass.

## Design

Desktop Commander 0.3.4 is stdio-only; Supergateway 4.3.1 adapts it to stateful
Streamable HTTP on 127.0.0.1:18787/mcp when private routing is disabled, or on
10.254.0.1:18788/mcp with native API-key authentication when private routing is enabled. The selected releases are upstream tags
v0.3.4 and v4.3.1. Nix builds the pinned 730-package node_modules closure using importNpmLock. npm lifecycle installers are disabled to prevent telemetry installation and unpinned Chromium downloads; browser/PDF conversion features are not admitted. Revalidate shell and file tools. Nix runs as a single-user local store inside the root directory; no host
daemon or host store is mounted. Build subprocesses inherit the execution
UID, mount boundary, nftables policy and cgroup resource ceilings.

The service receives a root-owned empty root directory, a private /dev and
/tmp, a private writable Nix store and selected public configuration
files, and its persistent 0700 state directory /var/lib/neko7-mcp.
The root directory and store parent directories remain root-owned.
Do not add host HOME, credentials, admin sockets or trusted Nix user status.
Nix's inner build sandbox is disabled only in the isolated single-user
store, because builders already run under the unprivileged service's OS
sandbox. This is not equivalent to hermetic per-derivation build isolation;
projects must not share trust within this identity if that is required.
UIDs 29871/29872 and TCP port 18787 are provisional; check for collisions
before switching. nftables denies non-loopback access to the MCP ports and
allows only root (local acceptance) and the connector UID to the private listener.
Direct MCP UID traffic to private IPs is blocked except DNS on port 53.
The same network and resource limits cover Nix builds because they do not
use the host daemon. DNS port 53 is an explicit exception. The dedicated 100 GiB image bounds the combined persistent store and workspace; disconnected PrivateTmp uses tmpfs under the service memory ceiling. Verify mounts and capacity before admitting external execution. Validate these boundaries
before admitting external execution. The private store duplicates runtime
and downloaded packages; measure its size and available disk space.

## Local acceptance (operator)

From the candidate checkout on neko7, do not activate before reviewing:

    getent passwd 29871
    getent passwd 29872
    getent group 29871
    getent group 29872
    sudo ss -ltnp 'sport = :18787'
    nix eval --raw .#nixosConfigurations.neko7.config.system.build.toplevel.drvPath
    nix build --no-link .#nixosConfigurations.neko7.config.system.build.toplevel

Absent UID/GID and port are expected before first activation.
On first migration of the previously tested unbounded runtime, stop MCP and run the storage provisioner documented in the Japanese guide before activation. After approved activation, start only the local service. Its ordered
neko7-mcp-seed dependency copies the launcher closure to the private store
as the execution UID. It uses the host daemon only for this fixed operator
selected copy and has no network namespace access. The runtime itself does
not receive the daemon socket. The seed reruns on subsequent starts;
the already copied store paths are reused. Stop both units before switching
to an updated runtime and restart explicitly after the switch.

    sudo systemctl start neko7-mcp
    sudo systemctl status neko7-mcp
    sudo ss -ltnp 'sport = :18787'
    sudo nft list table inet neko7_mcp
    sudo journalctl -u neko7-mcp -n 50 --no-pager
    python=$(nix build --no-link --print-out-paths nixpkgs#python3)
    sudo "$python/bin/python3" scripts/test-neko7-mcp.py

Require a loopback-only listener, actual initialization, tools/list, successful
start_process, negative filesystem/privilege controls, and a persistent marker
read through a second session. Restart the unit and rerun the test.

In a local MCP session execute the following (not an operator root shell):

    mkdir -p "$HOME/workspace"
    cd "$HOME/workspace"
    git init -q
    printf 'fn main() { println!("rust-ok"); }\n' > smoke.rs
    nix shell github:NixOS/nixpkgs/f68407657ad294471eb4b2e65d193df26edf729f#rustc github:NixOS/nixpkgs/f68407657ad294471eb4b2e65d193df26edf729f#gcc -c rustc smoke.rs -o smoke
    ./smoke

Expected stdout: rust-ok. For long builds use start_process with a short wait,
then read_process_output with its PID until completion; also save logs and
exit codes in the workspace. Running processes are not promised across
service restarts. Files are.

## External admission — private routing only

The Cloudflare tunnel is named `neko7` (host identity); the NixOS unit
`neko7-mcp-tunnel` retains its MCP-specific role name and selects the tunnel
by UUID read at runtime from root-only host credentials. Do not create a second tunnel.
The selected architecture is Cloudflare MCP Portal -> Gateway private hostname
route -> cloudflared -> mcp.neko7.internal (10.254.0.1/32:18788) ->
Supergateway with native API-key middleware -> Desktop Commander. No reverse proxy.
The dedicated dummy interface is unmanaged by NetworkManager and operator-started.
The connector and runtime have distinct UIDs. nftables denies non-loopback input
to the private address and MCP ports, unauthorized local clients, and connector
access to other private addresses except DNS. Supergateway reads the dedicated
upstream token via --apiKeyFile from its systemd credential directory.
Desktop Commander shares the runtime UID, so the upstream bearer is inside its
trust boundary; the separate tunnel credential and host secrets remain inaccessible.
The connector's public ingress catch-all is 404. No published origin or public
DNS route. The private endpoint uses HTTP within the Cloudflare tunnel; no
independent end-to-end TLS is asserted. Gateway policy restricts source to MCP
Portal traffic, and static upstream bearer is independent of client OAuth.
Host-local files (root:root 0400 inside a 0700 directory) and systemd LoadCredential keep both credentials out of Git and the Nix store. They are plaintext at rest; disk-level protection and backup are operator responsibilities. No rebuild is needed for rotation.
Cloudflare enrollment and policy changes are operator actions, not Nix activation.
Use the Japanese setup guide for local authenticated origin admission, negative tests, and
dashboard setup. No tunnel start until those gates pass.

## Rollback

    sudo systemctl stop neko7-mcp-tunnel neko7-mcp neko7-mcp-private-interface
    sudo nixos-rebuild switch --rollback

Disable the private hostname route or revoke its tunnel credentials independently as
appropriate. Do not delete the state directory; it is persistent user data.
Verify existing SSH, Tailscale and OBS services are unaffected.

## Evidence status

Operator evidence (2026-12-01 JST, cd10fdb): Nix validation and Compute host integration passed; actual neko7 test activation, runtime seed (5.617s), loopback listener, protocol/discovery/shell smoke, negative filesystem controls, independent Nix fetch, Rust compile/link/execute, restart persistence of the binary and registered rustc store path, and non-root loopback timeout passed. Store 3.0 GiB, state 577 MiB, root ext4 rw,relatime. The uploaded lock is byte-identical to Git blob 10bf18fde7a546dd76a034451a90bab3c5a769f0. Locked runtime and dedicated ext4 mount passed on operator host: same /dev/loop0, 98 GiB filesystem, 3.9 GiB used, local handshake and migration Rust marker passed. Direct authenticated private listener revision, Tailnet peer negative test, long-build lifecycle, and real ChatGPT/Access authentication remain unverified.
