# neko7 remote MCP (draft, local acceptance only)

This candidate is deliberately not enabled at boot. Do not start the tunnel
or expose the route until the security and resource acceptance tests pass.

## Design

Desktop Commander 0.3.4 is stdio-only; Supergateway 4.3.1 adapts it to stateful
Streamable HTTP on 127.0.0.1:18787/mcp. The selected releases are upstream tags
v0.3.4 and v4.3.1. npm resolves their transitive dependencies on first start:
this is **not** an independently locked MCP runtime. Nix runs as a single-user local store inside the root directory; no host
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
before switching. nftables denies non-loopback access to this port and
non-root direct loopback clients (except the configured tunnel UID).
Direct MCP UID traffic to private IPs is blocked except DNS on port 53.
The same network and resource limits cover Nix builds because they do not
use the host daemon. DNS port 53 is an explicit exception, and the private
store/workspace do not yet have a disk quota. Validate these boundaries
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
After approved activation, seed the private store while both MCP units
are stopped. This copies only the closure of the Nix-built launcher, as
the execution user. Never copy the entire host store or run the copy as root.
The host daemon is used by this operator-only copy, not by the MCP service.

    sudo systemctl stop neko7-mcp
    runtime=$(cat /etc/neko7-mcp-runtime)
    sudo -u neko7-mcp env HOME=/var/lib/neko7-mcp /run/current-system/sw/bin/nix copy --from daemon --to 'local?root=/var/lib/neko7-mcp-root' --no-check-sigs "$runtime"
    sudo -u neko7-mcp ln -sfn "$runtime" /var/lib/neko7-mcp-root/nix/var/nix/gcroots/neko7-mcp-runtime

Repeat the seed after a host generation changes the launcher path, with
the tunnel and service stopped. The local Nix store persists between
restarts and host generations. The no-check-sigs flag applies only to
copying the operator-selected local closure into this private store.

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
    nix shell github:NixOS/nixpkgs/f68407657ad294471eb4b2e65d193df26edf729f#rustc -c rustc smoke.rs -o smoke
    ./smoke

Expected stdout: rust-ok. For long builds use start_process with a short wait,
then read_process_output with its PID until completion; also save logs and
exit codes in the workspace. Running processes are not promised across
service restarts. Files are.

## External admission — blocked pending local tests and boundary review

Check whether a manually managed existing Cloudflare tunnel is already on
neko7 (systemctl list-units, cloudflared config and Cloudflare dashboard).
The repository has no configured tunnel. Do not replace an existing tunnel
or reuse an unprotected route. The proposed optional unit uses locally managed
tunnel credentials JSON, not the account-wide cert.pem. The pinned NixOS
cloudflared module lacks the originRequest.access option, so the upstream CLI
is used directly to require Access JWT verification by team and audience.

In Cloudflare Zero Trust create/reuse an MCP server application for the exact
HTTPS hostname and /mcp. Enable Managed OAuth and allow only the intended
identity; configure dynamic client registration or the exact ChatGPT OAuth
client redirect as required by the current UI. No bypass policy. Configure
DNS to the intended tunnel only, and verify that no alternate ingress route
can reach the origin without JWT verification. Do not expose a quick tunnel.
Use the existing neko7 age recipient and SOPS encrypted YAML (key
tunnel_credentials, value the tunnel credentials JSON as a string). Never
put plaintext in Git or the Nix store.

Example host module settings, after reviewing the boundary and obtaining
real nonsecret IDs and the encrypted manifest:

    local.neko7Mcp.tunnel = {
      id = "<tunnel UUID>";
      hostname = "<approved MCP hostname>";
      teamName = "<Access team name>";
      audience = "<Access application AUD>";
      sopsFile = <path to encrypted YAML>;
    };

Do not start the tunnel until the local tests and security admission pass. Stop both units before seeding an updated runtime.
After approval and a successful rebuild, manually start neko7-mcp-tunnel.
Check the generated ingress config and verify an unauthenticated external
POST to /mcp returns an auth challenge/denial, not a tool result.
Check from an independent non-root local account that direct origin access
is denied, and from a Tailnet peer that port 18787 is closed.
Then register the HTTPS /mcp URL as an OAuth Custom MCP in ChatGPT,
authenticate as the allowed identity, repeat hostname/file/Rust/long-running
tests, reconnect from another conversation and read the marker.
Verify unauthorized identity is rejected. If the OAuth discovery or
handshake fails, stop the tunnel; never switch to No Authentication.

## Rollback

    sudo systemctl stop neko7-mcp-tunnel neko7-mcp
    sudo nixos-rebuild switch --rollback

Disable the Access route or revoke its tunnel credentials independently as
appropriate. Do not delete the state directory; it is persistent user data.
Verify existing SSH, Tailscale and OBS services are unaffected.

## Evidence status

Source inspection only. Nix evaluation, build, service start, restart,
nftables behavior, protocol smoke, Rust compilation, and ChatGPT/Access
authentication are pending. The execution environment used to author this
candidate did not have Nix or outbound DNS to the npm registry.
