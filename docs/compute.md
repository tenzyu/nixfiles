# Compute platform


## Personal compute platform design

### Contract

NixOS configures the host. Incus manages dynamic instances. T3 Code manages agent sessions and projects. The Incus `lab` project is a shared execution permission boundary, not a T3 project or knowledge partition. No repository name is embedded in it. Do not add a custom scheduler, registry, governor or execution API. Use native systemd/Nix for finite jobs and NixOS tests for reproducible multi-machine evidence; use Incus for interactive or persistent environments.

Incus uses a directory pool on the existing filesystem. It does not require repartitioning, migration, or a new filesystem. Only the operator can access the default project. The restricted `lab` project has a separate NAT bridge and managed volumes. It prohibits arbitrary host disk, GPU, proxy, privileged container, and raw VM attachment. This does not provide network egress isolation from the rest of the host/LAN, per-agent identity, or a security sandbox for an agent already running as an administrator. Both projects share physical CPU, memory, and I/O. The `lab` project limits aggregate CPU, memory, and instance count. VM admission remains disabled until lifecycle tests pass. The configuration sets neither a storage quota nor automatic VM memory overcommit. Before a large experiment, inspect pressure stall information (PSI), available memory, disk space, and OOM logs.

The native preseed declares the pool, bridges, project and default profile. Incus merges these definitions at daemon initialization or restart and does not reconcile them continuously. Do not edit these definitions independently or use the default profile as a per-application configuration. Runtime-created instances and custom profiles remain Incus-owned. A soft Incus daemon restart is intended to preserve running guests. A host reboot stops all guests.

Existing declared services have explicit lifecycle boundaries independent of the old host-coupled release model. Minecraft, T3 Code and SplitCast now have independent native Nix deployment artifacts and generation profiles. Minecraft deliberately keeps its existing nspawn machine, data, Tailnet identity and backup protocol; converting an already independent machine to Incus would introduce an unnecessary data/identity and backup migration. T3 remains a single user control plane so it can operate Incus without exposing the management API outside loopback. SplitCast retains its pinned upstream manual parity gate and host GPU/audio prerequisites; no production service is started by this migration. The Nix daemon/remote builder, Tailscale, SSH, drivers and rootless Docker are host capabilities, not application releases. See [existing workload migration](#migrate-existing-neko7-workloads) for the concrete activation and rollback gates. No live data is moved by the PR.

### Tailnet-only ingress (host invariant)

No application listener, public port forward, DMZ, physical NIC passthrough or public reverse tunnel may expose services through neko7's uplink. External access uses authenticated Tailnet access (Serve, SSH forwarding, or a separately approved guest Tailnet identity). The MCP service has a separately approved Cloudflare private CIDR route; see [MCP](remote-development.md#neko7-remote-mcp). Neither permits a public origin listener. Never use Funnel or an Internet-facing reverse tunnel. Obtain operator approval before you publish an endpoint. The existing Proxmox/router port-opening prohibition remains unchanged.

The host selects the independent `tailnet-ingress` feature. Its native nftables inet table filters new TCP/UDP input and unsolicited forwarding arriving on the declared NAT uplink (`ens18`), including DNAT to any guest. It leaves loopback, internal interfaces, Tailnet traffic, outgoing connections and their replies unchanged. DHCP client traffic and the existing encrypted Tailscale UDP transport are exceptions to the guard, not new firewall openings; ICMP/control traffic remains governed by the ordinary firewall. The guard is not an outbound filter, and established connections are deliberately preserved. NixOS NAT port forwards and DMZ configuration are rejected at evaluation. Restricted Incus credentials cannot attach a physical NIC, add proxy devices or administer the shared network.

The packet filter blocks direct ingress. It does not protect against host administrators, arbitrary outbound tunnels or changes to Tailnet control-plane policy. Funnel uses outbound connectivity, so nftables cannot reliably distinguish it from legitimate Tailnet traffic. The operator must verify in the Tailnet policy that Funnel capability is not granted to neko7 or guest identities (including broad nodeAttrs selectors), and check `tailscale serve status --json` for any enabled `AllowFunnel` entries on those nodes. Do not modify existing Serve routes or Tailnet policy automatically. Verify other uplinks if hardware/network topology changes.

The separate ingress CI test uses real network namespaces with an allowed host listener, a routed guest and DNAT. It checks that the drop counters increase and that host and internal HTTP and outbound NAT still work. It does not substitute for actual Tailscale connectivity, current Tailnet policy or Proxmox firewall evidence.

### Resource ownership

| Resource | Owner |
| --- | --- |
| Host configuration, drivers, KVM, firewall, storage mounts and supervision | NixOS and systemd |
| Dynamic instances, images, volumes and networks | Incus |
| Immutable workload release pointer | Nix profile |
| OCI runtime objects | Rootless Docker |
| Disposable test topology | NixOS tests |
| Agent sessions and projects | T3 Code |
| Media transport and peer authentication | Splitcast |

Do not manage an object through two authorities. An authenticated overlay is a transport boundary, not application authorization. FEC does not provide encryption, identity or NAT traversal. A new transport must prove authentication, routing and failure behavior without widening physical ingress. The firewall does not confine egress. A future resource server must validate token issuer, audience, expiry and scope independently of the tunnel or overlay. Public publication requires separate approval.

### Independent workload releases

| Workload | Release | Mutable state |
| --- | --- | --- |
| Minecraft | `neko7-minecraft-system` (native nspawn) | World, service identity, Tailnet identity and lifecycle lock |
| T3 | `neko7-t3-runtime` (user service) | HOME, database, projects and provider credentials |
| Splitcast | `neko7-splitcast-runtime` (manual user service) | Credentials, peer configuration, GPU and audio |

Preserve existing service identities and endpoints. The host owns stable prerequisites; application releases advance through Nix profiles. T3 stays on the host and operates the restricted Incus lab. Do not move Minecraft into Incus solely to standardize the runtime. llama-cpp is a CLI, not a daemon. Disabled ARK, Rust and OpenCode candidates remain disabled.

CI evaluates host and artifact derivations, checks release independence, builds artifacts, and exercises a native nspawn profile upgrade and rollback with persistent data and an unrelated service unchanged. It does not prove live database rollback, physical media performance or deployment acceptance.

See [compute operations](#operate-the-personal-compute-platform), [workload migration](#migrate-existing-neko7-workloads) and [dashboard and preview](#operate-the-compute-platform-dashboard-and-preview-gateway).

## Operate the personal compute platform

### Contract

Review the [compute host design](#contract) before activation. Before a large experiment, inspect pressure stall information (PSI), available memory, disk space, and OOM logs.

### Tailnet-only ingress (host invariant)

Follow the [Tailnet-only ingress policy](#tailnet-only-ingress-host-invariant). Never use Funnel or an Internet-facing reverse tunnel. Obtain operator approval before publishing an endpoint.

### Before approved activation

- Check `ip -4 route`, `ss -ltn`, and existing Incus state. The proposed bridge ranges are 10.77.40.0/24 and 10.77.41.0/24; API port 8443 is loopback-only. Abort on overlap, existing incompatible storage pool, or port conflict. Do not reinitialize an existing Incus installation blindly.
- Confirm `/dev/kvm`, available memory and filesystem space. The operator has reported past MicroVM success; that is not an Incus acceptance result.
- Review the nftables transition: native Incus requires nftables with the NixOS firewall. Verify existing Minecraft NAT, Tailscale, SSH, T3 HTTPS and rootless Docker connectivity after activation. From a non-Tailnet uplink peer, confirm application TCP/UDP and forwarded guest connections fail; from a Tailnet peer, confirm SSH/Serve still work. Inspect `sudo nft list table inet tailnet_ingress` and the deny counters. Check the Tailnet policy for Funnel access. Use an out-of-band Proxmox console. Retain the previous generation.
- Build the host closure and pass the CI tests. Only then request explicit approval for activation. Neither merging nor CI results authorize activation.

### Enroll the existing T3 user once

After activation and verification of the daemon, as the normal user on the compute host, export only the public client certificate (the client creates its private key locally if absent):

```sh
umask 077
incus remote get-client-certificate > "$HOME/incus-lab-client.pem"
```

The operator runs the following commands in a separate approved administrative session:

```sh
sudo incus project show lab
sudo incus config trust add-certificate /home/tenzyu/incus-lab-client.pem --projects lab --restricted
sudo openssl x509 -in /var/lib/incus/server.crt -noout -fingerprint -sha256
```

The last command displays the server fingerprint. As the normal user, enroll the loopback remote and compare the prompted fingerprint to the operator's output before accepting:

```sh
incus remote add lab https://127.0.0.1:8443 --project lab
incus list lab:
```

Do not grant the agent `incus-admin` or `incus` group access, host socket access, or unrestricted TLS certificates. Never commit client credentials or trust tokens. The T3 process uses the user's ordinary Incus CLI configuration; if it cannot see the client config or executable, inspect its existing systemd environment before changing anything. Verify the certificate's restricted flag and lab project association using `sudo incus config trust list`. Revocation is an operator action via `incus config trust remove <fingerprint>`.

### Native dynamic execution

[Instance operations](#instance-operations-for-admitted-containers) documents read-only inventory, build-only workload artifacts and ephemeral lab containers. The [ingress contract](#tailnet-only-ingress-host-invariant) applies to transport experiments.

Run these as the enrolled user, including from an existing T3 project shell. Select a trusted image and pin its fingerprint for reproducible tests. Names below are examples; choose unique names per session.

```sh
incus image list images: debian/13
incus launch images:debian/13 lab:experiment --ephemeral
incus exec lab:experiment -- sh
incus file push ./artifact lab:experiment/tmp/artifact
incus stop lab:experiment
incus list lab:

```

Use `incus exec --user UID --group GID --cwd /home/USER` when an ordinary guest user is needed; create that account using the guest's own configuration. Incus VM exec needs a functioning guest agent. External aliases and image downloads are not CI fixtures. Durable VM operations are not admitted by this integration; managed volumes can survive instance removal if deliberately created separately. Before you stop an ephemeral instance, export the evidence you need. Incus deletes the instance when it stops.

An HTTP preview can listen on its instance address; discover it with `incus list lab:`. For remote browser access, an operator/client can use an existing SSH connection with local forwarding to that private address (for example `ssh -N -L 18080:INSTANCE_IP:8080 neko7`). Do not add public proxy listeners. For approved Tailnet HTTP endpoints, use an explicitly authorized Tailscale Serve route to a host-loopback listener; preserve existing Serve routes. Do not use Funnel. The generic Caddy gateway can publish operator-approved ephemeral routes without repository-specific host changes; the repository owns its build/start/test command and guest image if special dependencies are needed. See [platform operations](#operate-the-compute-platform-dashboard-and-preview-gateway). NixOS tests may instantiate any number of declarative guests without installing a project-specific host feature.

### Operations and dashboard

The operator can run `sudo incus list --all-projects`, `sudo incus info INSTANCE --project PROJECT`, `sudo incus monitor`, `systemctl --failed`, `systemd-cgtop`, and `tailscale serve status`. The bundled Incus UI uses the loopback API. Run `ssh -N -L 8443:127.0.0.1:8443 neko7`. Open https://localhost:8443/ui/ and authenticate with an explicitly enrolled browser certificate. Verify the server fingerprint; do not publish this API via Funnel. The UI shows Incus instances, not health of all native services or automatic preview links. The provisioned Grafana overview combines host metrics, systemd health, Incus inventory metrics, optional NVIDIA metrics and endpoint probes; native manager links are available through SSH. Dynamic route inventory remains in Caddy's admin API rather than a duplicate registry. See [platform operations](#operate-the-compute-platform-dashboard-and-preview-gateway).

### Evidence and recovery

CI builds the pinned native module and exercises real container lifecycle, restricted authorization, network reachability, cleanup and daemon restart independence. The separate service module checks and image builds do not prove exact-image Incus VM startup, update or restore. VM lifecycle admission is deferred; the restricted lab permits zero VMs. Do not deploy the personal-data VM images or rely on their recovery paths until the follow-up has passed. Hosted CI does not close actual host firewall coexistence, GPU parity, WAN behavior or physical performance.

On failed host acceptance, retain logs and use the previous NixOS generation through the approved console/recovery procedure. Disabling the feature does not migrate/delete Incus instance data; stop or export instances first. Do not remove `/var/lib/incus` or repeat initialization as a recovery shortcut.

## Instance operations for admitted containers

Nix manages releases. Incus manages instances and mutable state. After the operator approves and activates the neko7 configuration, run these commands:

```sh
just
just images
just status
just instances
just lab experiment
just lab-stop experiment
```

The first four commands are read-only. To use ephemeral `lab` containers, enroll a restricted client. Export required results before stopping a container. Incus deletes ephemeral containers when they stop. The lab permits eight allocated instances, zero VMs, eight aggregate CPUs and 8 GiB of memory. The defaults are two CPUs and 2 GiB of memory. These limits restrict allocation. They do not guarantee available host resources or impose a storage quota. The operator default project remains trusted.

Syncthing and Immich image/system outputs are **build-only candidates**. Standalone service tests and image builds are not exact-image lifecycle proof. VM launch, persistent creation, backup, update, restore, and retirement procedures require further evidence. No real-data operation is admitted here. See [compute platform](#operate-the-personal-compute-platform), [platform operations](#operate-the-compute-platform-dashboard-and-preview-gateway) and [incumbent workload migration](#migrate-existing-neko7-workloads).

## Operate the compute platform dashboard and preview gateway

### Resource ownership

See [compute platform resource ownership](#resource-ownership). Do not manage the same live resource with two tools.

### Dashboard and observability

Use an existing authenticated SSH connection over the Tailnet. Do not use Funnel. Run:

```sh
ssh -N -o ExitOnForwardFailure=yes \
    -L 13000:127.0.0.1:13000 \
    -L 9090:127.0.0.1:9090 \
    -L 8443:127.0.0.1:8443 \
    -L 18080:127.0.0.1:18080 \
    -L 3773:127.0.0.1:3773 neko7
```

Open http://localhost:13000/d/neko7-platform/. Grafana provides a read-only viewer. The configuration creates no default administrator or public listener. Any local host user can read local telemetry; this is not an isolation boundary between agents. Prometheus scrapes every 30 seconds. It retains data for 7 days and targets a retention size of 2 GB. The write-ahead log and head block use additional space. Incus metrics use a distinct local read-only HTTPS listener without client auth; the management API retains its certificate authentication. The metrics scrape accepts the local self-signed certificate; never apply that exception to a remote host. GPU data requires the actual NVIDIA driver/device. Systemd system units, endpoint probes and Incus instance labels are native inventory. User-unit details, journals, historical GPU per-process data and runtime route inventory are not unified; inspect `journalctl --user`, `journalctl -u UNIT`, `incus monitor`, and native Caddy API below. No unauthenticated telemetry listener is opened to Tailnet or LAN. Do not add a public proxy for Grafana or Prometheus.

### Generic preview gateway

For an app that requires the browser's origin root, an authorized SSH client should use `ssh -N -L 18081:GUEST_IP:APP_PORT neko7`; browser http://localhost:18081/. An SSH SOCKS forward (`ssh -N -D 127.0.0.1:1080 neko7`) is also available for an authorized client; it is not a new host listener or an agent-specific proxy.

For a short, supervised, operator-approved HTTP sharing session only, use the native Caddy API. Never publish an ephemeral agent instance to a less-trusted audience via an IP-only route; use SSH instead. Loopback permission is not an upstream allowlist. This is not an autonomous publication controller. The gateway binds only loopback TCP 18080 and is cgroup-restricted to local/Incus lab addresses. Root or the service account owns the admin socket. Never grant agents unrestricted access to the Caddy admin API, even if they can request a preview. This is a separate proxy process, not the authentication gateway for production. No route is installed at boot. Confirm the instance identity and application port. Substitute the instance IP address and a unique name in the following example:

```sh
sudo incus list --project lab
sudo curl -fsS --unix-socket /run/neko7-preview/admin.sock http://localhost/config/apps/http/servers/preview/routes
jq -n --arg dial '10.77.41.42:8080' '{
  "@id":"example-preview",
  match:[{path:["/p/example/*"]}],
  handle:[{handler:"rewrite",strip_path_prefix:"/p/example"},
          {handler:"reverse_proxy",upstreams:[{dial:$dial}]}]
}' | sudo curl -fsS --unix-socket /run/neko7-preview/admin.sock \
  -X PUT -H 'Content-Type: application/json' --data-binary @- \
  http://localhost/config/apps/http/servers/preview/routes/0
curl -fsS http://127.0.0.1:18080/p/example/
```

Use one operator writer. For concurrent changes, use Caddy's `ETag` and `If-Match` headers. The example path strips the prefix; root-relative assets, cookies, WebSockets with absolute paths and redirects may require app base-path support. For arbitrary applications prefer SSH local forwarding with their own origin. Different path routes share one browser origin. Never co-host mutually untrusted previews with credentials. Use isolated browser profiles or origins, or SSH. Use an approved, unused Tailscale Serve HTTPS port (example 8446) pointing to http://127.0.0.1:18080, after checking `tailscale serve status --json` and Tailnet ACL. Do not overwrite existing routes; do not enable Funnel. Without explicit approval, only the SSH path is available. Publication is not implicit in instance creation.

Remove a route before destroying/reusing the instance address:
```sh
sudo curl -fsS --unix-socket /run/neko7-preview/admin.sock -X DELETE http://localhost/id/example-preview
```
A gateway restart discards all ephemeral routes. Without a matching route, Caddy returns HTTP 404. Stop sharing immediately when target identity cannot be continuously confirmed; on any uncertain lifecycle event restart the gateway before sharing again. Never grant route administration to an agent. Do not retain routes across IP reuse. There is no automatic agent publication, TTL, endpoint registry or cross-origin safety guarantee. Native Caddy route inventory is the source of truth.

### Personal data workloads (independent Incus VM artifacts)

Syncthing and Immich have independent pinned build-only image/system outputs and standalone NixOS service tests. Immich uses the reviewed existing unstable pin rather than permitting insecure stable packages. Run `just images` to list the images. Build them with `nix build --no-link .#neko7-syncthing-image .#neko7-immich-image`. Do not import/launch these images with real data, enroll guest identities, or perform VM updates/backups/restores until the exact-image lifecycle and hardware gates in the follow-up pass. No live migration or publication is approved.

## Migrate existing neko7 workloads

### Target and authority

Review the [workload ownership and release design](#independent-workload-releases) before you change a profile.

### First cutover with operator approval

Before activation, inventory all live system and user units, `machinectl list`, `incus list --all-projects` if installed, rootless Docker, Serve state, and the current Minecraft guest/profile. This source migration cannot attest to undeclared manually started services. Record active unit PIDs, existing profiles, routes, application version and current system generation. Do not print credentials or raw Tailnet inventory externally.

Do not update `flake.lock` during cutover. Build all three artifacts at the reviewed checkout:

```sh
nix build --no-link --print-out-paths .#neko7-minecraft-system
nix build --no-link --print-out-paths .#neko7-t3-runtime
nix build --no-link --print-out-paths .#neko7-splitcast-runtime
```

Seed the profile with the currently running Minecraft system. Do not install a new server version. Run `game diagnose minecraft`. Confirm that no process holds the lifecycle lock and that no unresolved job guard exists. Follow the existing backup procedure. The old and new host generation will use the same machine name, veth, mount paths, UID/GID and world. Do not create a second machine with these paths or the same Tailnet identity. As operator, from a known healthy running machine:

```sh
old=$(sudo nixos-container run neko7-mc -- readlink -e /run/current-system)
test -n "$old" && test -x "$old/init" || exit 1
p=/nix/var/nix/profiles/per-container/neko7-mc/system
sudo test ! -e "$p" && sudo test ! -L "$p" || {
    echo "Existing profile: inspect and reconcile; do not overwrite blindly" >&2
    exit 1
}
sudo mkdir -p "$(dirname "$p")"
sudo nix-env --profile "$p" --set "$old"
```

If a profile already points at the same incumbent, retain it rather than reseeding. For T3 and SplitCast, compare the pinned packages, unit and generated TOML against the incumbent. Existing T3 sessions and provider credentials stay in the original account; no new HOME or T3 database is created. Preserve the incumbent unit and private generated configuration receipts. If the live versions differ, stop and reconcile instead of blindly installing a downgrade.

Open an SSH session as `tenzyu`, independent of T3. Verify that the existing XDG state directory matches the evaluated Home Manager `stateHome`. Run:

```sh
pdir="${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles"
mkdir -p "$pdir"
t3=$(nix build --no-link --print-out-paths .#neko7-t3-runtime)
sc=$(nix build --no-link --print-out-paths .#neko7-splitcast-runtime)
test -x "$t3/bin/t3" && test -x "$t3/bin/codex" || exit 1
test -r "$sc/share/systemd/user/splitcast-production.service" || exit 1
# First enrollment only; inspect existing profiles if either exists.
for p in "$pdir/t3-runtime" "$pdir/splitcast-production"; do
    test ! -e "$p" && test ! -L "$p" || exit 1
done
nix-env --profile "$pdir/t3-runtime" --set "$t3"
nix-env --profile "$pdir/splitcast-production" --set "$sc"
```

The candidate host refuses activation with missing profiles. Do not run from a T3 session that would be interrupted. Explicitly approve the maintenance window, stop any manually active SplitCast production unit (do not start a gated unit), confirm Minecraft has a verified restorable backup, and activate the reviewed host generation. The first change to service definitions may restart the affected service. Future workload software updates do not require a host rebuild. Keep Proxmox console access and prior system generation. Do not delete the old profile or data.

After cutover verify the Minecraft guest points to the incumbent profile, its Tailnet identity and world remain unchanged, and perform a real player login plus backup/recovery acceptance. Verify T3's HTTP response, paired client reconnect, provider login and a real project command; confirm Serve 8445 remains unchanged. Inspect SplitCast's generated unit and gate without executing it. Repeat existing SSH, Tailscale, Docker and Nix distributed-build acceptance. If any required check fails, revert the host generation and preserve all profiles/data for diagnosis.

### Independent releases after cutover

Build the artifact from a reviewed revision before changing its profile. Native Nix profile generations provide a GC root and rollback. For an application version update, leave the host declaration unchanged.

Minecraft: coordinate the exclusive existing lifecycle lock and job guard throughout the stop/profile/start transaction. Take and verify a backup first; do not overlap with any game operator or raw container operation. Use the root-owned lock directory and do not clear an unconfirmed native job guard. Stop the entire container, confirm inactive, set the profile, start it and inspect the guest version, Tailscale connectivity and player login. Example commands below build before acquiring the existing lifecycle lock. Run the mutation block in a separate, approved operator session; a lock conflict, unresolved guard, failed stop or non-inactive machine aborts it. If interrupted during a native job, reconcile the manager state before retrying. Do not bypass the existing game operator's backup procedure:

```sh
candidate=$(nix build --no-link --print-out-paths .#neko7-minecraft-system)
# Only after a verified backup and a clean game diagnose result.
sudo bash -euo pipefail -s -- "$candidate" <<'SH'
candidate=$1
profile=/nix/var/nix/profiles/per-container/neko7-mc/system
lock=/run/nixfiles-game-locks/minecraft.lock
test -x "$candidate/init"
test -f "$lock" && test ! -L "$lock"
exec 9<"$lock"
flock -n -x 9
test ! -e "$lock.job" && test ! -L "$lock.job"
systemctl stop container@neko7-mc.service
test "$(systemctl show -p ActiveState --value container@neko7-mc.service)" = inactive
test "$(systemctl show -p MainPID --value container@neko7-mc.service)" = 0
nix-env --profile "$profile" --set "$candidate"
systemctl start container@neko7-mc.service
nixos-container run neko7-mc -- readlink -e /run/current-system
SH
```

On failed acceptance, reacquire the same exclusive lifecycle lock (including guard and job-state checks), stop the machine, use `sudo nix-env --profile "$profile" --rollback`, restart and verify. Software rollback does not revert world data. A newer Minecraft version may migrate saves irreversibly. Restore an independently verified backup only with explicit approval.

T3: use an independent SSH session, stop the same user unit, advance its profile, then start that same unit. Roll back the profile and restart if the new server fails acceptance. A newer T3 database schema may require its own application backup/recovery; no automatic state downgrade.

```sh
candidate=$(nix build --no-link --print-out-paths .#neko7-t3-runtime)
profile="${XDG_STATE_HOME:-$HOME/.local/state}/nix/profiles/t3-runtime"
systemctl --user stop t3code-neko7.service
nix-env --profile "$profile" --set "$candidate"
systemctl --user start t3code-neko7.service
```

SplitCast: stop any active unit first, build the pinned profile, advance it, and run `systemctl --user daemon-reload`. This profile deliberately preserves the upstream migration gate and manual activation; do not start it merely because a build passed. Roll back using `nix-env --profile "$profile" --rollback` and daemon-reload. GPU/media parity and any future activation require separate authorization.

Native profile updates are performed by the operator, not automatically by arbitrary Coding Agents. The agent's dynamic Incus lab capability remains restricted. No custom lifecycle API is introduced.

### Evidence

See the [workload migration test scope](#independent-workload-releases). Complete the approved first cutover before you claim production acceptance.

## Explicit QEMU guest capability on neko7

The former `proxmox-guest` pseudo-feature enabled both
`qemu-guest-profile` and `qemu-guest-agent` implicitly.
`qemu-guest-agent` only repeated `services.qemuGuest.enable = true`.
`qemu-guest-profile` already supplies `services.qemuGuest.enable = lib.mkDefault true`
and the Virtio initrd module lists. Both are source declarations, not
proof of guest-agent runtime operation.

NixOS already exposes the native option
[`services.qemuGuest.enable`](https://github.com/NixOS/nixpkgs/blob/nixos-26.05/nixos/modules/virtualisation/qemu-guest-agent.nix).
The host can select the profile directly without a Proxmox-specific wrapper:

```nix
configurations.nixos.neko7.module.local.features.qemu-guest-profile.enable = true;
```

The refactor removes the redundant `qemu-guest-agent` and `proxmox-guest` feature
registrations and retains the existing profile.
This reduces an implicit dependency path and removes a double definition.
Do not change `system.stateVersion`, guest network, containers, or
host activation as part of this refactor.

Acceptance requires `checks.x86_64-linux.framework` and all three NixOS
`system.build.toplevel.drvPath` evaluations to pass. The Nix test asserts
`qemu-guest-profile` is selected **only** on neko7, native
`services.qemuGuest.enable` remains true, and all expected Virtio
initrd modules are preserved. Runtime guest-agent handshake to the
Proxmox hypervisor and a boot check require separate approval.

To roll back, revert the Git commit to restore the two aliases and the prior
declarative values. Never treat a green CI as a completed VM reboot.
