# Validation

Run checks in an isolated checkout on neko7. The [MCP sandbox](neko7-mcp.md) cannot verify host builds.

~~~sh
just revision
just validation-plan
just check framework.suites.features
just check
~~~

[Framework suites](../../tests/framework/) run together as `framework`, including file collision checks in disposable homes. Put fixtures in subdirectories. Use `perSystem.frameworkSuites.<suite>.<case>` beside the feature for interactions such as an override changing a generated service. Simple package selections and Preservation paths need only their declarations. The [aggregate](../../modules/checks/validation.nix) includes new checks by default. The plan lists focused checks, the patched subset and deferred checks with their reasons.

Use ordinary `perSystem.checks` for the default job. Register a check in
`perSystem.patchedChecks` if it needs the import store. For a separate job,
set `perSystem.deferredChecks.<name>.check`, `reason` and `runBy` together. Both
forms publish the same `checks.<system>.<name>` output. Use one form per check.

`just validation-plan` lists each deferred check with its execution policy.
Run any one locally with `just check NAME`.

| `runBy` | Execution |
| --- | --- |
| `stateful` | Nix validation runs `validation.stateful` on integration changes. Nix selects all checks with this value. |
| `compute-host` | [Compute host integration](../../.github/workflows/compute-host.yml) runs dedicated jobs and the personal workload matrix. Add a job or matrix entry for new platform checks. |
| `neko5-system` | The neko5 system build requires the check through `system.checks`. |
| `on-demand` | Run explicitly when changing the covered integration. Use `just check codex-rtk` for the Codex hook VM and `just check splitcast-configs` for SplitCast. |

For a named assertion about an evaluated machine, define a boolean under
`perSystem.hostContracts` beside the host or feature that requires it. [Host policy](../../modules/checks/host-policy.nix) reports failing names. Register extra [cache producer](../../modules/checks/cache-producer.nix) outputs under `perSystem.cacheInputs.<name>` with the feature.

## GitHub Actions

Run `just check-ci` for the [PR check matrix](../../scripts/ci/test_plan.py). The [planner](../../scripts/ci/plan.py) uses both sides of a rename. PRs confined to documentation and framework tests skip integration workflows. All other PRs and pushes to main and develop run both integrations, so relocating a feature cannot silently drop VM coverage.

Dispatch [Nix validation](../../.github/workflows/nix-validation.yml) for the aggregate, MCP VM and [Btrfs recovery VM](../adr/0004-neko5-system-state.md) or [compute integration](../../.github/workflows/compute-host.yml) for workloads and platform VMs. Dispatch tests the selected ref. A PR tests the merge result. Before merging changes to privileges, migrations or service lifecycles, obtain the relevant integration evidence on the candidate. Record skipped checks separately. Use `just check-all` for all declared checks.

## Private CI binary cache

On a push to main, the [trusted workflow](../../.github/workflows/neko5-kernel.yml)
joins the Tailnet with a short-lived identity. It sends an empty `POST /main`
to the [kernel-notify endpoint](../../modules/hosts/neko7/network/endpoints.nix) on neko7. The [hook](../../scripts/ci/kernel_hook.py) checks the
source tag through Tailscale WhoIs. HTTP 202 acknowledges the queue request.
The sender cannot choose a revision or a build command.

The [producer](../../scripts/ci/produce-kernel.sh) resolves main once and pins
all requests to that commit. It roots the selected Jay package, operator-rom
and the daily neko5 kernel in the system daemon store. The ROM wrapper
retains its patched monitor. Nix builds missing dependencies as needed.
No system generation is a prebuild target. An independent package failure
leaves the other builds eligible and fails the service. Inspect
`journalctl -u neko5-kernel.service -b` and run `just kernel notify` on
neko7 after fixing the cause. Boot also queues main. Notifications received
during a build coalesce into a follow-up run.

Harmonia serves the daemon store directly. GC roots control retention.
Anyone with access to the endpoint can request other known store paths.
Keep the listener and hook inside the Tailnet and restrict both ports.
Enroll neko5 using the [verified public key](nix-remote-realisation.md#signed-http-cache).
Harmonia does not serve the isolated MCP store.

The [receiver](../../scripts/ci/receive_cache.py) evaluates its own main
checkout with `just cache-plan`.
It waits up to four hours for the daily kernel, modules, Jay,
ROM wrapper and monitor. It checks the pinned signature, copies the closure
without compiling and compares NAR hashes, sizes and references. The runner
checks the scheduler configuration and assembles the initrd. On main pushes,
`validation.patched` uses the import store while `validation.standard` runs
independently on a public runner. A manual cache run checks the full aggregate.
A failed import leaves the workflow red. A later push can supersede the waiting run.
Pull requests, develop and ordinary validation dispatches use public upstreams
without this Tailnet identity. The stateful and compute jobs stay separate.

### neko5 kernel

The [neko7 service](../../modules/hosts/neko7/kernel/producer.nix) requests
the daily image and modules. Nix reuses existing outputs and builds missing ones.
The recovery specialisation uses the
unmodified nixpkgs Zen kernel. Nix can substitute its image and modules
from the official cache. The producer does not request them.
Compare their exact paths with the failed request.

~~~sh
just value neko5 boot.kernelPackages.kernel.outPath
just value neko5 specialisation.neko5-recovery.configuration.boot.kernelPackages.kernel.outPath
~~~

The optional daily `kcache` request has zero build slots. A missing seed leaves
the previous backend available. Before promotion, the service verifies the
store contents and requires a locally built output with no references.
The [decoder](../../scripts/kernel/seed.py) validates the layout and size
before updating the read-only backend. Never add a writable sandbox path
or place private debug data in the shared cache. Build users can read it.
See [kernel reuse](neko5-kernel-profile.md#reuse-across-kernel-generations)
for retention, recovery and measurement.

Run `just check cache-producer` for queue and
producer tests. With operator-rom already built in the daemon store, run
`just check-cache` for a disposable signed cache
and empty destination stores. Only a main workflow run exercises the actual
GitHub identity, notification, import and runner validation together.

#### Connect the producer once

1. Keep the GitHub Environment `nix-cache-production` restricted to main.
   In the Tailscale policy, create
   `tag:nix-kernel-ci` with an admin owner. Grant that source only the TCP ports for `nix-cache` and `kernel-notify`
   from `just cache-plan | jq "{cachePort,notifyPort}"`
   to the exact tailnet IP of neko7. Check existing broad grants too. The
   endpoint can serve other store paths known to a client, so protect this
   identity. Do not grant SSH, subnet routes or general tailnet access.
2. In [Trust credentials](https://console.tailscale.com/admin/settings/trust-credentials)
   create a GitHub Actions OpenID Connect identity. Use issuer
   `https://token.actions.githubusercontent.com`, Auth Keys write limited to
   that tag, and the exact production environment subject. The standard
   subject is `repo:tenzyu/nixfiles:environment:nix-cache-production`.
   For [immutable GitHub subjects](https://docs.github.com/en/actions/reference/security/oidc)
   use `repo:tenzyu@OWNER_ID/nixfiles@REPO_ID:environment:nix-cache-production`
   with IDs from `gh api repos/tenzyu/nixfiles --jq '[.owner.id,.id]'`.
   Require custom claims `ref=refs/heads/main` and
   `workflow_ref=tenzyu/nixfiles/.github/workflows/neko5-kernel.yml@refs/heads/main`.
3. On neko7 with a GitHub CLI login allowed to manage environment variables,
   run `just kernel connect CLIENT_ID AUDIENCE`. This sets the nonsecret
   `TS_CLIENT_ID`, `TS_AUDIENCE` and `NEKO7_CACHE_KEY` using the local public
   key. Do not copy the signing secret. Verify the pin with `just cache-key`.
4. After merge and approval, activate main on neko7 and neko5.
   Run `just kernel notify` and inspect `journalctl -fu neko5-kernel.service`.
   Check `systemctl is-active neko5-kernel.path neko5-kernel-hook.socket`.
   Exercise the relay with
   `gh workflow run neko5-kernel.yml -R tenzyu/nixfiles --ref main`.
   Check the import step for warnings and the host journal for HTTP 202.

To suspend automatic production until reboot, run
`sudo systemctl stop neko5-kernel.path neko5-kernel-hook.socket` and let
any build finish. Disable the federated identity to revoke future connections.
A local `just switch` on neko5 retains its normal SSH-NG build path.

Keep the corresponding source, patches, configuration and license records
for previously distributed binaries. Stopping uploads does not withdraw
existing downloads or revoke credentials.

## Catppuccin source updates

The Firefox, Starship and palette assets are snapshots of the locked upstream
package outputs. Evaluation reads these source files instead of realizing theme
derivations. Other Catppuccin sources retain their upstream identities.

After updating the Catppuccin input or its internal nixpkgs input, run
`bash modules/features/desktop/_catppuccin/refresh.sh` on x86_64-linux and review
and stage `modules/features/desktop/_catppuccin/` together with `flake.lock`. The module rejects
a snapshot whose source hashes do not match the lock. The refresh may compile
Whiskers once; normal evaluation does not run the refresh. The ordinary
validation gate forbids import from derivation, not normal build dependencies.
