# Operate the neko7 CI cache

## Private CI binary cache

On main pushes the [workflow](../../../.github/workflows/neko5-kernel.yml)
sends an empty `POST /main` to [neko7](../../../modules/hosts/neko7/network/endpoints.nix)
with short-lived Tailnet identity. The [hook](../../../modules/ops/cache-delivery/notify_hook.py)
checks tags via Tailscale WhoIs. HTTP 202 means queued. Senders control
neither revision nor command.

The [producer](../../../modules/ops/cache-delivery/build-outputs.sh) pins main once per run.
A package failure fails the service but allows independent builds.
Inspect `journalctl -u neko5-kernel.service -b`, fix and retry on neko7
with `just kernel notify`. Boot queues main. Mid-build notifications
trigger one follow-up.

Harmonia serves known daemon paths beyond GC-rooted targets, excluding
isolated MCP storage. Restrict both ports to authorized Tailnet clients.
Enroll neko5 with the [verified key](nix-remote-realisation.md#signed-http-cache).

The [receiver](../../../modules/ops/cache-delivery/receive_cache.py) evaluates the same plan as `just cache-plan` on its
own main checkout and waits up to four hours for outputs. Both enrollment and receipt use `.producer.host` and `.producer.keyName` from that plan. Imports require the pinned signature and matching
NAR hashes, sizes and references. Failures fail CI without local compilation.
The runner checks scheduling and assembles the initrd. Main runs
`validation.patched` against imports and `validation.standard` independently
on a public runner. Later pushes can supersede waits. Manual cache runs
check the full aggregate. PRs, develop and normal dispatches use public
upstreams without private identity. Stateful and compute jobs remain separate.

### neko5 kernel

Compare failed paths. The [neko7 service](../../../modules/hosts/neko7/kernel/producer.nix)
requests the daily image and modules, skipping recovery. Recovery uses stock nixpkgs Zen
eligible for official substitution.

~~~sh
just value neko5 boot.kernelPackages.kernel.outPath
just value neko5 specialisation.neko5-recovery.configuration.boot.kernelPackages.kernel.outPath
~~~

Optional daily `kcache` has zero build slots. Missing seeds preserve the prior
backend. Promotion requires verified store contents and a reference-free
local build. The [decoder](../../../modules/ops/kernel/seed.py) checks layout and size
before updating the read-only backend. Build users can read it. Never share
private debug data or add writable sandbox paths. See [kernel reuse](neko5-kernel-profile.md#reuse-across-kernel-generations)
for retention, recovery and measurement.

Run `just check cache-producer` for queue and producer tests. With operator-rom
in the daemon store, `just check-cache` uses a disposable signed cache and empty
destinations. Only main exercises GitHub identity, notification, import and
runner validation together.

#### Connect the producer once

1. Restrict GitHub Environment `nix-cache-production` to main. Give admins
   ownership of `tag:nix-kernel-ci`. Grant this tag only TCP `nix-cache` and `kernel-notify`
   from `just cache-plan | jq "{cachePort,notifyPort}"` to neko7's exact Tailnet IP.
   Check broad grants. Exclude SSH, subnet routes and general Tailnet access.
2. In [Trust credentials](https://console.tailscale.com/admin/settings/trust-credentials)
   create a GitHub Actions OIDC identity. Set issuer
   `https://token.actions.githubusercontent.com` and limit Auth Keys write
   to that tag. Require exact subject `repo:tenzyu/nixfiles:environment:nix-cache-production`.
   For [immutable subjects](https://docs.github.com/en/actions/reference/security/oidc)
   use `repo:tenzyu@OWNER_ID/nixfiles@REPO_ID:environment:nix-cache-production`
   with IDs from `gh api repos/tenzyu/nixfiles --jq '[.owner.id,.id]'`.
   Require custom claims `ref=refs/heads/main` and
   `workflow_ref=tenzyu/nixfiles/.github/workflows/neko5-kernel.yml@refs/heads/main`.
3. On neko7, use GitHub CLI with environment variable permissions.
   Run `just kernel connect CLIENT_ID AUDIENCE` to set public `TS_CLIENT_ID`,
   `TS_AUDIENCE` and `NEKO7_CACHE_KEY`. Never copy the signing secret.
   Verify the local public key pin with `just cache-key`.
4. After merge and approval, activate main on neko7 and neko5.
   Run `just kernel notify` and inspect `journalctl -fu neko5-kernel.service`.
   Check `systemctl is-active neko5-kernel.path neko5-kernel-hook.socket`.
   Test with `gh workflow run neko5-kernel.yml -R tenzyu/nixfiles --ref main`.
   Check import warnings and host journal HTTP 202.

To suspend until reboot, run
`sudo systemctl stop neko5-kernel.path neko5-kernel-hook.socket`.
Let builds finish. Disable the federated identity to revoke future connections.
Local neko5 `just switch` retains SSH-NG.

Retain source, patches, configuration and licenses for distributed binaries.
Stopping uploads neither withdraws downloads nor revokes credentials.
