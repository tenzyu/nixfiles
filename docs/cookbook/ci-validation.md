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

## Shared CI binary cache

The signed public [tenzyu Cachix cache](https://app.cachix.org/cache/tenzyu)
reuses selected runtime outputs of the ordinary focused validation build. CI,
the native NixOS daemons and the isolated neko7 worker consume the pinned
policy in [shared-caches.json](../../modules/50-features/nix/_internal/shared-caches.json).
The existing Numtide and SplitCast policies remain independent. No client needs
a write token; native Nix and selector4nix keep their existing provider order
and the private Harmonia remains Tailnet-only.

The focused validation job publishes Jay, ROM and AgentTransfer on a push or dispatch of
the canonical main branch, after its build attempt (including an unsuccessful
aggregate result, but not a cancelled run or failed setup). The GitHub Environment
`nix-cache-production` must be restricted to main and contain the
cache-scoped `CACHIX_AUTH_TOKEN`. Do not add a repository-wide write token.
The environment and job condition are distinct enforcement boundaries.
Merged main code and its maintainers are trusted; a cache signature is not a
deployment approval. Protect main from unreviewed changes when granting other
people repository write access.

[cache-roots.nix](../../scripts/ci/cache-roots.nix) derives candidates from the
actual selected packages and admits public package families by upstream
repository, public archive provenance and declared application license.
Nix owns all revision, patch, vendor and compiler-dependent output identities.
Ordinary flake.lock, source revision, vendor and patch changes need no
publication-policy edit. Trusted main review owns those changes, including
any changed source or dependency redistribution obligations. A different
upstream origin or unsupported declared license excludes the package.
Metadata checks do not independently prove a license or detect private bytes
embedded by a trusted build recipe; review such changes before merging.
An output and its exact package verification gate must both belong to the
focused validation derivation graph and be present in the same store. Each
gate's own derivation requisites must contain every admitted custom member.
Jay runs its offline version command. ROM and AgentTransfer use their
respective `package-*` checks. AgentTransfer also runs the private drive tests
during its build. The common cache-publication policy check must also pass.
A successful gate is a valid output of the exact check derivation, not a
generic job status or a package output standing in for a test.
An unrelated failed check leaves aggregate validation red but does not
invalidate independently successful package gates. Failed, missing, stale or
unrelated gates cannot authorise publication. Missing outputs are skipped,
not built for publication. The [publisher](../../scripts/ci/cache-publication.py) audits
each runtime closure, permits only reviewed custom members and verifies every
other member's metadata and signature against the official NixOS cache.
An unknown member excludes that root. The union's uncompressed NAR size is
bounded by 4,000,000,000 bytes per admission; the hosted free quota and LRU
govern total retained compressed storage across runs and other publishers.
Cachix's default NixOS upstream avoids duplicate upstream uploads. Retain
that setting. No system generation, Home Manager generation, VM image, arbitrary build
dependency, derivation, check output or private object is a publication root.

The pinned Cachix client is substituted with builds prohibited; no hook,
store scan, cache credential on PRs, or second build of a package is needed.
The token is passed only to the publishing child; it is not included in Nix
evaluation or the plan. After upload, a fresh isolated store with builds and
remote builders disabled must resolve the exact roots and runtime references
using the pinned keys and signature checking. Admission, delivery and cold
consumption receipts are independent of the validation result. Publication
and verification errors are reported as warnings so they cannot turn a
successful existing validation into a test failure. No successful verification
means no proven delivery. The cold store is not a live host or a VM.

### neko5 kernel

[neko7](../../modules/00-hosts/neko7/kernel-producer.nix) queues main once at boot. Run
`just kernel-notify` on neko7 to queue it manually. The path unit consumes
a pending directory before resolving main. Notifications during a build
coalesce into one follow-up check. A reboot recreates the request.
Its [producer](../../scripts/ci/produce-kernel.sh) uses a dynamic user, no
GitHub credential and no checkout from a personal home directory. It requests
one locked kernel derivation with the [shared core count](../../scripts/kernel/cache.nix) and keeps the image, modules and
compiler cache rooted. An unchanged revision skips evaluation when runtime roots exist,
the admitted and result seeds match and the shared index is readable. After a failure (including Git HTTP 403), fix access and notify again.
There is no periodic retry. Intermediate revisions can be superseded.

The [GitHub workflow](../../.github/workflows/neko5-kernel.yml) builds Kconfig and
policy checks first. It probes the public cache with builds disabled.
It joins the tailnet and sends an empty `POST /main` to TCP 5001 even on a hit.
The [hook](../../scripts/ci/kernel_hook.py) checks the peer tag via local
Tailscale WhoIs. HTTP 202 acknowledges queueing only. No public webhook,
revision input or GitHub secret is required on neko7. An offline host gets
a workflow warning and catches up at boot.
On a miss, CI checks the exact store paths from its
own main checkout against the pinned Harmonia key. It verifies signatures
before copying, compares NAR identities after copying, and runs the existing
closure audit and builds the selected initrd before runtime publication. It waits up to four hours for runtime
outputs. A newer push supersedes the waiting job. No hosted kernel compile,
SSH session or self-hosted Actions runner is required.

Only the verified image and modules are runtime roots. The PDS, sleep credit
and alternative scheduler gates still apply. The separate `kcache` admission
runs after runtime verification and can wait another ten minutes. The public
tenzyu.cachix.org payload may include debug information and build paths.
Only self-contained kernel compiler objects up to 1 GiB are admitted.
Binary entries start with 0xff. After every 31 consecutive Nix base32
characters the encoder inserts a NUL, breaking potential 32-character store
hashes without Base64 expansion. This encoding provides no secrecy.
The reader also accepts signed Base64 seeds. Deploy the updated producer
on neko7 before the first binary seed promotion. An older producer cannot
decode that seed and retains its previous backend until upgraded.
Nix disallows references on the seed output. CI checks entry headers,
the byte budget and the signed, single-path closure before publication.
The neko7 producer first requests image and modules with local and remote
compilation disabled. Only a runtime miss enables the main build. The
separate seed request always has zero build slots. A missing seed is
retried on the next notification. CI sends a second notification after
verifying a newly published seed. A locally built seed can feed the existing
CI admission path immediately via the result-kcache GC root.

Inspect `journalctl -u neko5-kernel.service -b` for the admission result.
A missing local output (`unavailable`) or unreachable public metadata
(`pending`) leaves the runtime usable and retries on the next notification. Check
the preceding Nix error for transport failures and the main workflow for
publication progress. Seed probes request fresh narinfo because the default
[negative TTL](https://nix.dev/manual/nix/stable/command-ref/conf-file.html#conf-narinfo-cache-negative-ttl)
can outlast publication. The daemon can restrict client settings.

For a new seed, the public metadata probe alone grants no trust.
[`nix store verify`](https://nix.dev/manual/nix/stable/command-ref/new-cli/nix3-store-verify.html)
checks local contents and requires a signature over the local NAR fingerprint
with the pinned tenzyu key. A verification failure (`rejected`) fails the
unit and preserves the previous backend. Compare `nix path-info --json`
for the logged path locally and with `--store https://tenzyu.cachix.org`.
Check narHash, narSize, references and the public signature. Never make the
service user trusted to suppress a daemon warning. A successful promotion
logs `admitted`. A still-rooted identical seed with an index logs `unchanged`
and skips decoding across unrelated main commits.

The systemd state directory owns both. The pre-build hook exposes
only the public-kcache root and decoded public data. A matching derivation
name can request reads. It grants no producer privileges. The dynamic
service user writes files, Nix build users can only read them. Never add
a writable sandbox path or put private debug outputs there.

The seed is a history-dependent side output. Selection by recency and
manifest contents can yield distinct NARs at the same input-addressed path.
A signature mismatch must stop promotion. Keep the existing CI NAR and
reference checks. A future migration could publish a separate
content-addressed artifact indexed by the verified kernel derivation.
Lab directories are never uploaded. See [kernel experiments](neko5-desktop.md#kernel-experiments).

#### Connect the producer once

1. Keep the GitHub Environment `nix-cache-production` restricted to main.
   Retain its cache-scoped Cachix token. In the Tailscale policy, create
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
4. After merge, update neko7 to main and run `just switch` there once.
   Run `just kernel-notify` and inspect `journalctl -fu neko5-kernel.service`.
   Check `systemctl is-active neko5-kernel.path neko5-kernel-hook.socket`.
   Exercise the relay with
   `gh workflow run neko5-kernel.yml -R tenzyu/nixfiles --ref main`.
   Check the notification step for warnings and the host journal for HTTP 202.

To suspend automatic production until reboot, run
`sudo systemctl stop neko5-kernel.path neko5-kernel-hook.socket` and let
any build finish. Disable the federated identity to revoke future connections.
A local `just switch` on neko5 retains its normal SSH-NG build path.
For the GPL-2.0-only kernel retain the pinned recipe, sources, patches
and generated config for each published revision.

### Corresponding source and redistribution

The focused validation package families are Jay (GPL-3.0-only), [AgentTransfer](../../pkgs/agenttransfer/package.nix)
(MIT, [local changes](../../patches/agenttransfer)) and operator-rom
(EUPL-1.2, upstream ROM and its local symlink wrapper).
The pinned Nixpkgs inputs, upstream source archives and vendored Cargo and Go inputs
in the reviewed source revision identify the corresponding source, including
dependency sources, license texts, build instructions and local modifications.
See [Jay upstream](https://github.com/mahkoh/jay),
[ROM upstream](https://github.com/manic-systems/rom),
[Jay's local package selection](../../modules/50-features/desktop/jay.nix),
[ROM's wrapper](../../pkgs/operator-rom/package.nix),
[Jay patches](../../patches/jay) and [ROM patches](../../patches/operator-rom).
The public git history retains the exact `flake.lock`, patches and recipe
for each reviewed version. The registry emits exact binary identities and current source provenance;
the admission receipt records the git commit, exact package gate identities,
output paths and upstream revisions. These are evidence, not a second approval lockfile. From that source
revision, the complete pinned application source and Cargo vendor trees
(including their license files) can be obtained with:

~~~sh
nix eval --json .#checks.x86_64-linux.validation.publicationRoots
nix build --no-link --print-out-paths \
  .#nixosConfigurations.neko5.config.local.jay.package.src \
  .#nixosConfigurations.neko5.config.local.jay.package.cargoDeps \
  .#packages.x86_64-linux.operator-rom.monitor.src \
  .#packages.x86_64-linux.operator-rom.monitor.cargoDeps
~~~

These are source retrieval commands, not publication commands. Keep the
corresponding-source directions and license notices available alongside the
public cache's project documentation; review any new source or license
obligation during ordinary source/lockfile review. The application license
metadata gate does not audit all vendored dependency licenses automatically.
The official runtime cache identity checks are technical evidence, not a
blanket legal determination for future outputs. SplitCast's
existing independent redistribution review and cache are unchanged.

### Evidence and recovery

Run the offline admission check with
`neko7-build submit .#checks.x86_64-linux.cache-publication`.
For a real signed protocol test with an already realised ROM output in the
isolated worker store, run `python3 scripts/ci/test-cache-publication-store.py`.
It exercises an ephemeral file cache, repeated publication, cold substitution,
wrong keys, corrupted NARs and missing references without a production token.
On a Nix build host with sandbox namespace support, the same script's
`partial-gates` mode builds deliberately failing fixture aggregates with
`--keep-going` and checks that independent valid gates remain admissible.
Where builds are delegated to a separate worker, realise the successful
fixture gates and attempt the three failed aggregates from
[test-cache-publication-gates.nix](../../scripts/ci/test-cache-publication-gates.nix)
through that worker, then run the script's `verify-partial-gates` mode in
the same store. The latter verifies store state, not the scheduling behavior
of a single cold build.
For live admission without publishing, after attempting focused validation
in the same store, run `python3 scripts/ci/cache-publication.py prepare /tmp/cache-plan.json`.
Only main's actual publication receipt establishes Cachix delivery.

A new lockfile may temporarily select runtime dependencies not yet available
in the official NixOS cache. Admission then skips the affected root rather
than publishing unreviewed dependencies; rerunning main validation after the
upstream cache catches up needs no policy change.

An ordinary cache miss, eviction or failed substitution is not a new
deployment failure policy: Nix may build from source via the existing builder.
The negative narinfo TTL is 30 seconds so recently published outputs can be
discovered again. Signature checks remain mandatory. In a cache outage remove
the shared cache policy in a reviewed generation or use the prior generation;
the existing private cache and remote-builder configuration are unchanged.
Disable production publication by removing the main job's write step and
revoke its cache-scoped credential if needed. Credential revocation and public
key removal are separate actions; a host rollback does not revoke a token or
delete an already public object.

Add regression tests for local behavior or privilege contracts not covered upstream. Prefer a native option override, a negative fixture, or a real protocol test that falsifies the contract. Fixed values and order are justified only when the behavior or policy depends on them. Do not mirror implementation literals as an independent configuration catalog.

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
