# Personal compute platform design

## Contract

Incus `lab` shares credentials and hardware across sessions. It isolates neither agents nor outbound traffic. Reserve the default project for operators. Review [the container tests](../../../modules/checks/_compute-host/compute-host-test.nix) before changing privileges.

Incus merges preseed pool, bridges, project and default profile only at daemon initialization or restart. Never edit these independently or customize the default profile per app. Incus owns runtime instances and custom profiles. Soft daemon restarts should preserve guests. Host reboots stop them all.

## Tailnet-only ingress (host invariant)

Obtain operator approval before publishing. Require authenticated Tailnet access via Serve, SSH forwarding or separately approved guest identities. [MCP](../../human/cookbook/neko7-mcp.md) also has an approved Cloudflare private CIDR route. Never expose services through neko7's uplink via listeners, forwards, DMZ, physical NIC passthrough or reverse tunnels. Never use Funnel. Keep origins private. Never open Proxmox/router ports.

On NAT uplink `ens18`, `tailnet-ingress` filters new TCP/UDP input and unsolicited forwarding including guest DNAT. Loopback, internal, Tailnet, outbound, reply and established traffic stay unchanged. DHCP client and encrypted Tailscale UDP exceptions open no ports. Ordinary firewall rules govern ICMP/control. Evaluation rejects NixOS NAT forwards and DMZ. Restricted Incus credentials prohibit physical NICs, proxy devices and shared network administration.

nftables cannot constrain administrators, Tailnet policy or outbound tunnels such as Funnel, which resembles legitimate traffic. Verify that Funnel grants exclude neko7 and guest identities, including broad nodeAttrs selectors. Check `tailscale serve status --json` for enabled `AllowFunnel` entries on each node. Never change Serve routes or policy automatically. Recheck uplinks after topology changes.

Namespace CI checks that drops increase for direct host and guest ingress, including DNAT, while internal and host HTTP and outbound NAT work. Verify actual Tailscale connectivity, current policy and Proxmox firewall separately.

## Resource ownership

| Resource | Owner |
| --- | --- |
| Host configuration, drivers, KVM, firewall, storage mounts and supervision | NixOS and systemd |
| Dynamic instances, images, volumes and networks | Incus |
| Immutable workload release pointer | Nix profile |
| OCI runtime objects | Rootless Docker |
| Disposable test topology | NixOS tests |
| Agent sessions and projects | T3 Code |
| Media transport and peer authentication | Splitcast |

Give each object one owner. An authenticated overlay cannot authorize applications. FEC supplies no encryption, identity or NAT traversal. Test new transports for authentication, routing and failures without wider ingress. This firewall does not confine egress. Future resource servers must independently validate token issuer, audience, expiry and scope. Public exposure requires separate approval.

## Independent workload releases

| Workload | Release | Mutable state |
| --- | --- | --- |
| Minecraft | `neko7-minecraft-system` (native nspawn) | World, service identity, Tailnet identity and lifecycle lock |
| T3 | `neko7-t3-runtime` (user service) | HOME, database, projects and provider credentials |
| Splitcast | `neko7-splitcast-runtime` (manual user service) | Credentials, peer configuration, GPU and audio |

Keep service identities and endpoints. The host supplies prerequisites. Nix profiles advance releases. T3 stays on the host and operates the restricted Incus lab. Never move Minecraft to Incus solely for uniformity. Use llama-cpp only as a CLI. Keep ARK, Rust and OpenCode disabled.

The [lifecycle test](../../../modules/checks/_compute-host/workload-lifecycle-test.nix) uses a disposable guest. Verify live database recovery and physical media performance separately.

See [compute operations](../../human/cookbook/compute-host.md), [workload releases](../../human/cookbook/workload-releases.md) and [dashboard and preview](../../human/cookbook/compute-platform-operations.md).
