# Validation

Local operators and GitHub Actions build the same `checks.x86_64-linux` derivations.

Use a local checkout on neko7 for focused checks: `neko7-build submit .#checks.x86_64-linux.<name>`. Retrieve its status and logs before accepting the result. Keep the queued checkout unchanged. Use implementation PRs for review; do not publish verification-only refs. When integration is authorized, run aggregate CI on the actual `develop` tree. See [MCP](neko7-mcp.md) for job recovery.

Discover the current check registry and the actual aggregate admission plan rather than maintaining a second command catalog:

~~~sh
nix run .#operator -- validation-plan
nix eval --json .#checks.x86_64-linux --apply builtins.attrNames
nix build -L --no-link .#checks.x86_64-linux.framework
nix build -L --keep-going --no-link --option allow-import-from-derivation false .#checks.x86_64-linux.validation
~~~

Every registered check joins the ordinary aggregate by default. Only the named, reasoned deferred checks in [checks.nix](../../modules/10-foundations/checks.nix) are excluded (the aggregate itself cannot be a member). A missing deferred check name is an evaluation error. The plan is a projection of the same membership used to construct the aggregate, not an independently maintained inventory. Stateful and expensive checks remain callable by their native names; the CI workflows own when they run. A deferred check is not a pass. Desktop artifact checks are independently owned by the application-scope, clipboard, capture and notification contracts, so launcher verification does not pull the capture build into its dependency graph.

Framework unit and configuration suites are the direct Nix files in [tests/framework](../../tests/framework/). Each returns nonempty native `lib.runTests` cases and is admitted automatically, including case names without the `test` prefix. Fixtures live in `fixtures/`. Do not add a separate suite manifest or a test selection list. The `framework` check is the aggregate; for a focused iteration build `.#checks.x86_64-linux.framework.suites.<suite>` (for example `features`), which uses the same suite without evaluating unrelated cases.

Nix derivation dependencies and substitution replace source-diff-based test selection. Use the same checks at different admission boundaries:

| Boundary | Evidence due |
| --- | --- |
| Local change | Relevant native check on neko7; no verification-only remote ref |
| PR to develop | Aggregate validation, MCP lifecycle VM, compute integration |
| PR to another feature branch | Aggregate validation and MCP lifecycle VM; dispatch compute integration if needed |
| Push to develop | Aggregate validation, stateful MCP VM checks, compute integration |
| PR to main or push to main | Same integration evidence on that candidate |
| On demand | Dispatch either workflow on the selected ref; use the relevant native check locally for earlier feedback |

A PR that changes a privilege boundary, state migration, workload lifecycle or VM behavior needs relevant integration evidence before merge; run that check on the local candidate or dispatch the workflow. A skipped or absent job is deferred evidence, not a pass. A dispatch on a feature branch checks its head, not the PR merge commit. Verify the actual integrated tree on develop before promoting or activating it.

Each workflow cancels superseded runs for the same event and ref; a manual audit does not cancel a push or PR run. No source-path selector is needed. Never interpret a substituted check as a fresh hardware measurement. NixOS machine tests use native `runNixOSTest`; `nix flake check` runs all declared checks when requested. Evaluation does not build, boot or activate a system.

When you set `cache_strict=true` in GitHub Actions, the workflow runs the signed SplitCast cache copy audit. The audit verifies the pinned outputs and closure in an isolated store. It does not test the live neko7 daemon. The source-owned substituter and signing key are scoped to the enabled consumer role. No external cache availability probe is an ordinary PR gate; `checks.x86_64-linux.splitcast-cache-cli` checks syntax, help and rejection of invalid arguments offline.

## Private CI binary cache

On a push to main, the [trusted workflow](../../.github/workflows/neko5-kernel.yml)
joins the Tailnet with a short-lived identity. It sends an empty `POST /main`
to neko7 on TCP 5001. The [hook](../../scripts/ci/kernel_hook.py) checks the
source tag through Tailscale WhoIs. HTTP 202 acknowledges the queue request.
The sender cannot choose a revision or a build command.

The [producer](../../scripts/ci/produce-kernel.sh) resolves main once and pins
all requests to that commit. It roots the selected Jay package, operator-rom
and the daily neko5 kernel in the system daemon store. The ROM wrapper
retains its patched monitor. Nix builds missing dependencies as needed.
No system generation is a prebuild target. An independent package failure
leaves the other builds eligible and fails the service. Inspect
`journalctl -u neko5-kernel.service -b` and run `just kernel-notify` on
neko7 after fixing the cause. Boot also queues main. Notifications received
during a build coalesce into a follow-up run.

Harmonia serves the daemon store directly. GC roots control retention.
Anyone with access to the endpoint can request other known store paths.
Keep the listener and hook inside the Tailnet and restrict both ports.
Enroll neko5 using the [verified public key](nix-remote-realisation.md#signed-http-cache).
The isolated MCP worker has its own store. A successful worker build alone
does not populate Harmonia.

The [receiver](../../scripts/ci/receive_cache.py) evaluates its own main
checkout with `nix eval --json .#checks.x86_64-linux.cache-producer.plan`.
It waits up to four hours for the daily kernel, modules, Jay,
ROM wrapper and monitor. It checks the pinned signature, copies the closure
without compiling and compares NAR hashes, sizes and references. The runner
checks the scheduler configuration and assembles the initrd. It runs focused
validation in the same store even if import failed. A failed import leaves
the workflow red. A later push can supersede the waiting run.
Pull requests, develop and ordinary validation dispatches use public upstreams
without this Tailnet identity. The stateful and compute jobs stay separate.

### neko5 kernel

The [neko7 service](../../modules/00-hosts/neko7/kernel-producer.nix) requests
the daily image and modules. Nix reuses existing outputs and builds missing ones.
The recovery specialisation uses the
unmodified nixpkgs Zen kernel. Nix can substitute its image and modules
from the official cache. The producer does not request them.
Compare their exact paths with the failed request.

~~~sh
host=.#nixosConfigurations.neko5.config
nix eval --raw "$host.boot.kernelPackages.kernel.outPath"
nix eval --raw "$host.specialisation.neko5-recovery.configuration.boot.kernelPackages.kernel.outPath"
~~~

The optional daily `kcache` request has zero build slots. A missing seed leaves
the previous backend available. Before promotion, the service verifies the
store contents and requires a locally built output with no references.
The [decoder](../../scripts/kernel/seed.py) validates the layout and size
before updating the read-only backend. Never add a writable sandbox path
or place private debug data in the shared cache. Build users can read it.
See [kernel reuse](neko5-kernel-profile.md#reuse-across-kernel-generations)
for retention, recovery and measurement.

Run `neko7-build submit .#checks.x86_64-linux.cache-producer` for queue and
producer tests. With operator-rom already built in the daemon store, run
`python3 -B scripts/ci/test-receive-cache.py` for a disposable signed cache
and empty destination stores. Only a main workflow run exercises the actual
GitHub identity, notification, import and runner validation together.

#### Connect the producer once

1. Keep the GitHub Environment `nix-cache-production` restricted to main.
   In the Tailscale policy, create
   `tag:nix-kernel-ci` with an admin owner. Grant that source only TCP 5000 and 5001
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
   run `just kernel-connect CLIENT_ID AUDIENCE`. This sets the nonsecret
   `TS_CLIENT_ID`, `TS_AUDIENCE` and `NEKO7_CACHE_KEY` using the local public
   key. Do not copy the signing secret. Verify the pin with `just cache-key`.
4. After merge and approval, activate main on neko7 and neko5.
   Run `just kernel-notify` and inspect `journalctl -fu neko5-kernel.service`.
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
`bash scripts/desktop/refresh-catppuccin-assets.sh` on x86_64-linux and review
and stage `assets/catppuccin/` together with `flake.lock`. The module rejects
a snapshot whose source hashes do not match the lock. The refresh may compile
Whiskers once; normal evaluation does not run the refresh. The ordinary
validation gate forbids import from derivation, not normal build dependencies.
