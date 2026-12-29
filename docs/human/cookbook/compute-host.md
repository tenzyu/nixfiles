# Operate the personal compute platform

Review [lab and ingress boundaries](../../agent/memory/compute-host-design.md#contract).
Before large experiments, check memory, disk, pressure stalls and OOM logs.

## Before approved activation

- Check `ip -4 route`, `ss -ltn` and existing Incus state. Stop for overlap with
  10.77.40.0/24 or 10.77.41.0/24, incompatible pools or loopback API port
  8443 conflicts. Avoid blind reinitialization.
- Confirm `/dev/kvm`, memory and disk space.
- Incus shares nftables with the NixOS firewall. After activation check Minecraft
  NAT, Tailscale, SSH, T3 HTTPS and rootless Docker. Verify application TCP/UDP
  and guest forwarding fail from a non-Tailnet uplink peer. Test SSH and Serve
  from the Tailnet. Inspect `sudo nft list table inet tailnet_ingress`, deny
  counters and Funnel policy. Use an out-of-band Proxmox console. Keep the prior generation.
- Build the host closure and pass CI before requesting explicit activation
  approval. Neither merge nor CI grants it.

## Enroll the existing T3 user once

After activation, verify the daemon. As the regular host user, export only
the public certificate. The client creates missing private keys locally.

```sh
umask 077
incus remote get-client-certificate > "$HOME/incus-lab-client.pem"
```

In a separate approved administrative session, the operator runs

```sh
sudo incus project show lab
sudo incus config trust add-certificate /home/tenzyu/incus-lab-client.pem --projects lab --restricted
sudo openssl x509 -in /var/lib/incus/server.crt -noout -fingerprint -sha256
```

As the regular user, compare the prompt with the operator's server
fingerprint above before accepting the loopback remote.

```sh
incus remote add lab https://127.0.0.1:8443 --project lab
incus list lab:
```

Deny agents `incus-admin` and `incus` membership, host socket access and
unrestricted TLS certificates. Never commit credentials or trust tokens.
T3 uses ordinary user CLI settings. For missing configuration or binaries,
inspect its systemd environment first. Verify lab restriction and project
with `sudo incus config trust list`. Only the operator revokes access with
`incus config trust remove <fingerprint>`.

## Native dynamic execution

See [Instance operations](compute-instances.md) for inventory, build artifacts
and ephemeral containers. Follow the [ingress contract](../../agent/memory/compute-host-design.md#tailnet-only-ingress-host-invariant)
for transport experiments.

As the enrolled user (including in T3), pin a trusted image fingerprint for
reproducibility and choose unique session names. Export evidence before
stopping the ephemeral instance. Stopping deletes it.

```sh
incus image list images: debian/13
incus launch images:debian/13 lab:experiment --ephemeral
incus exec lab:experiment -- sh
incus file push ./artifact lab:experiment/tmp/artifact
incus stop lab:experiment
incus list lab:

```

For ordinary guest access, create the account inside the guest and use
`incus exec --user UID --group GID --cwd /home/USER`. VM exec requires a guest
agent. CI excludes external aliases and downloads. Durable VMs remain
unsupported. Separately created managed volumes can survive removal.

Find the HTTP preview address with `incus list lab:`. Forward privately with
`ssh -N -L 18080:INSTANCE_IP:8080 neko7`. Never add public listeners or use
Funnel. Approved Tailnet HTTP requires an authorized Serve route to host
loopback. Preserve existing routes. See [platform operations](compute-platform-operations.md)
for operator-approved ephemeral Caddy routes. Projects own build, start and
test commands and any custom guest image. Declarative NixOS test guests
need no project-specific host feature.

## Operations and dashboard

Operators can use `sudo incus list --all-projects`, `sudo incus info INSTANCE --project PROJECT`,
`sudo incus monitor`, `systemctl --failed`, `systemd-cgtop` and `tailscale serve status`.
For the loopback Incus UI run `ssh -N -L 8443:127.0.0.1:8443 neko7`.
Open https://localhost:8443/ui/ and verify the server fingerprint. Use an
explicitly enrolled browser certificate. Never expose it through Funnel.
The UI covers instances only. See [platform operations](compute-platform-operations.md)
for Grafana, native managers over SSH and Caddy's authoritative route inventory.

## Evidence and recovery

CI builds the pinned module and tests real containers, restrictions,
reachability, cleanup and daemon restart independence. Hosted checks cannot
establish host firewall coexistence, GPU parity, WAN behavior or physical
performance. The lab allows zero VMs. Service tests and builds leave exact-image
Incus startup, updates and restore unverified. Defer personal-data deployment
and reliance on recovery until follow-up passes.

If acceptance fails, retain logs and recover the previous generation through
the approved console procedure. Stop or export instances before disabling
Incus. Disabling neither migrates nor deletes data. Never remove `/var/lib/incus`
or repeat initialization for recovery.
