# Whole-DAG remote realisation

Optimise time to an identical locally usable output and minimise total
network traffic, not individual package build times. A slow client WAN
makes per-derivation remote scheduling and intermediate output transfers
expensive. Use matched native phase timings and actual transfer counters for performance comparisons.

## Daily system operations

Use `just update` to refresh the lock file, or `just update nixpkgs home-manager`
to update selected inputs. The recipe reads the existing `gh auth token`
for github.com and appends an invocation-local `extra-access-tokens`
setting to `NIX_CONFIG`, preserving existing credentials and settings.
An explicitly configured GitHub token takes precedence. If login is missing,
run `gh auth login --hostname github.com` first. The recipe does not write
credentials to files, commit the lock file, or activate a generation.
Avoid dumping the child process environment or Nix configuration while
credentials are in use.


From the nixfiles checkout on a configured NixOS host:

```sh
just plan          # inspect the selected system
just build         # realise, keep result, no activation
just switch        # realise and activate the exact output with NH
just boot          # realise and stage the next boot generation
just switch nix    # use the native evaluator instead of iets
```

The recipes infer the local hostname and use the existing SSH-NG machine
policy when configured; otherwise they realise through the local daemon.
The default evaluator is the pinned iets, with the native evaluator
available explicitly. No build failure triggers an implicit fallback.
The local OS adapter and standalone remote realisation share a nonblocking directory-inode lock for the checkout's result resource. It is held through realization, publication and (for switch/boot) NH activation. Concurrent cooperating operations fail before building or modifying result; plan does not acquire the result lock. Different working directories and direct native Nix/NH calls are outside this lock. The script verifies the returned system path and result link before passing that exact path to NH. It never activates a previously saved result
after a failed build. NH owns generation/specialisation handling.
No global changes are made to Nix, NH, or iets command semantics. Normal activation
output hides known successful systemd-run housekeeping messages while
preserving the package diff, unit changes, warnings and other output.
A nonzero activation exits with the failure status and prints its full
transcript. Set `NIXFILES_VERBOSE=1 just switch` (or `boot`) to see the
unfiltered native output. Explicit NH confirmation or elevation settings
also bypass the filter to preserve interactive prompts.
Interactive `just build`, `just switch`, and `just boot` render a phase
view: evaluation, remote realisation, runtime import, local root and activation, as applicable. The execution adapter declares the ordered phase plan; authentication pauses the active remote/import phase rather than restarting a completed phase. Each phase reports its actual
monotonic duration and pending/running/done/skipped/failed state. A local
output hit skips remote realisation and import, including their authentication checks; the local
route has a single native evaluate-and-realise phase.

The renderer consumes Nix and iets internal-json Activity events. It shows
active work and a completed/expected count only when a native aggregate
reports both values. A silent daemon has unknown progress; elapsed time
and individual activity stop events are not completion percentages.
Authentication and NH activation suspend redraws, retaining the controlling
terminal and compact diagnostics. Failure preserves the original exit
status and does not activate a partial result. Cancellation closes the acknowledged control channel before another stage can begin; the renderer waits for its execution adapter to exit. It cannot undo an already-started NH activation or guarantee that an independent Nix daemon has stopped its work. Inspect native state before retrying.

The existing NIXFILES_VERBOSE=1 mode, explicit NH interactive overrides,
non-terminal output, terminals without Python, and just plan retain line-oriented/native behaviour.
The renderer is an invocation-local Python standard-library process, not a
daemon, scheduler or privilege provider.

## Use the existing Nix stores

From a checkout on a client with one configured SSH-NG build machine:

```sh
# Evaluate a single named static output; do not activate.
target=.#nixosConfigurations.neko5.config.system.build.toplevel
bash tools/operator/remote-realise.sh --plan "$target"
bash tools/operator/remote-realise.sh "$target"
# Opt in to the pinned alternative evaluator:
bash tools/operator/remote-realise.sh --iets "$target"
# Also accepts an instantiated derivation or another flake package.
# An optional second argument selects an output other than "out".
```

The operator recipe is `nix run .#operator -- remote-realise "$target"`.
It uses native Nix evaluation. The shell entrypoint additionally accepts
a pre-instantiated .drv or the explicit `--iets` evaluator option. The
latter resolves the root and uses iets's `--no-build` to register sources
and derivations as the user; these phases may instantiate inputs or
substitute sources even with `--plan`. The standalone remote-realise recipe defaults to native Nix; the daily OS recipes default to iets. Check native/iets derivation identity before using the
alternative evaluator for an activation. The result is the selected output,
not every output of a multi-output package.

The common execution boundary is an instantiated derivation and an
expected static output path. A native remote-store build sends the
derivation closure; the remote daemon realises the whole DAG with its
own capacity limits. The client then realises the opaque output path
using Nix's ordinary substitution scheduler. Configured signed caches
retain precedence over the authenticated private builder, which is
added only for this invocation with priority 1000. Independent NARs can
be fetched concurrently from both classes of provider; there is no
closure-wide cache-then-SSH import barrier. Build-only intermediates do
not need to return. The SSH transport uses compression and a connection
bound equal to the configured machine's slots (currently four). Overall
substitution concurrency follows the existing Nix setting
`max-substitution-jobs` (default 16). The script records phase wall times,
checks output identity, and creates the ordinary local result GC root.
An already-valid output skips the remote phases.

## Signed HTTP cache pipeline

The neko7 `nix-cache-server` feature uses the native NixOS Harmonia
3.3.0 cache module. It serves the existing Nix store on TCP 5000 with
socket activation and zstd HTTP compression. The separate nftables
input chain drops that port on all interfaces except loopback and
Tailscale. The native firewall permits it only on the Tailnet interface.
Restrict Tailnet access to intended clients in the Tailnet ACL: the cache
exposes valid store paths and build metadata to permitted peers, and is
not a per-user authorization service. Do not publish it via Funnel.

On neko5, `nix-cache-client` reuses the selector4nix v0.11.0 upstream
service module. Its official static musl release is hash-pinned in
`pkgs/selector4nix` rather than building a second Rust toolchain. The
proxy listens only on 127.0.0.1:5496. It races narinfo queries to the
configured public caches and Harmonia, with a small preference for
public caches. The returned narinfo keeps the signature and rewrites
the NAR URL to the winning upstream. Native Nix continues to schedule
and verify concurrent NAR imports directly; neither a second NAR store
nor a new downloader is required. The direct public caches and direct
Harmonia remain lower-priority providers. The existing authenticated
SSH-NG substitution route remains the last candidate during whole-DAG
import, including the first deployment before enrollment.

Range streaming is deliberately disabled: Harmonia 3.3.0 serves raw
NAR byte ranges and skips through the NAR stream to reach an offset.
Its zstd middleware excludes partial responses. Moreover, selector4nix
v0.11.0 only forwards User-Agent, not Accept-Encoding, on proxied NAR
requests. Unconditional chunking or proxying would sacrifice compressed
wire volume. Upstream URL rewrite preserves Nix's compression negotiation.
Range scheduling can be revisited with materialized compressed NARs or a
validated upstream implementation; the primary route is compression-first
multi-object scheduling, not single-file segmented downloading.

### First deployment

Activate the server first, using a recovery-capable console. On neko7:

```sh
git pull --ff-only origin develop
just switch
just cache-key
```

The one-shot signing service generates its identity once outside the Nix
store, under root-only `/var/lib/nix-cache-signing`, and Harmonia receives
the secret through systemd LoadCredential. It refuses implicit rotation
if an existing public key disagrees. Back up that secret securely.
`just cache-key` prints only the public key. Copy it from the authenticated
console or SSH session; do not discover trust through unsigned HTTP.

Then on neko5:

```sh
git pull --ff-only origin develop
just switch
just cache-trust 'neko7-cache-1:REPLACE_WITH_VERIFIED_PUBLIC_KEY'
```

Run enrollment with no Nix builds in progress: it writes the root-owned
optional Nix configuration include, starts selector4nix, checks its local
endpoint, and restarts the Nix daemon to load the new configuration.
An existing different key is rejected. Before enrollment there is no
new dependency on the HTTP cache or proxy.

After enrollment, existing commands (`just switch`, `nix build`, NH,
and daemon-backed iets) use the configured cache pipeline.
Open [the local selector dashboard](http://127.0.0.1:5496/) for its
provider status; direct NAR transfers are tracked by Nix, not the proxy.
The default Nix substitution slots and HTTP connection pool remain the
data-plane concurrency limits. Do not interpret the dashboard as a
complete WAN transfer meter.

### Recovery and verification

Check the effective configuration and endpoints:

```sh
nix config show | grep -E '^(substituters|trusted-public-keys|require-sigs) ='
curl -fsS http://neko7:5000/nix-cache-info
curl -fsS http://127.0.0.1:5496/nix-cache-info
systemctl status selector4nix.service
```

The proxy metadata TTL is 30 seconds, and whole-DAG import bypasses
Nix's negative narinfo cache after remote realisation. Nix's positive
metadata cache can still contain a stale upstream URL after server GC.
A chosen provider's failed NAR download is not guaranteed to fail over
transparently; retry after refreshing metadata or disable enrollment.
No failed import is activated.

To disable the new route without removing its key backup, run with Nix
idle on neko5:

```sh
sudo mv /var/lib/nix-cache-client/nix.conf /var/lib/nix-cache-client/nix.conf.disabled
sudo systemctl stop selector4nix.service
sudo systemctl restart nix-daemon.service
```

The previous signed public caches and SSH-NG path remain available.
Restore the include and restart the services to re-enable. Key rotation
requires an explicit authenticated new public-key enrollment; never set
`require-sigs = false` to work around a failed signature.

The loopback integration test is
`tools/operator/test-http-cache-pipeline.sh SELECTOR_PACKAGE HARMONIA_PACKAGE UNSIGNED_FIXTURE_PATH`.
It runs the actual release binaries with isolated stores, asserts that
both providers are selected, checks zstd response headers and wire size,
rejects an untrusted signature, and imports byte-identical paths using
the pinned fixture key. It does not measure the production Tailnet
throughput or exercise systemd activation on the live hosts.


Once the output is present locally, any Nix frontend can reuse it:
`nix`, `iets`, NH, or nixos-rebuild. Activation is a separate explicit
operation. For example, after inspection:

```sh
nh os boot "$(readlink -e result)"
```

There is no automatic activation, fallback, GC, profile or generation
change. Ordinary distributed builds remain available for small updates
and recovery; `max-jobs=0` continues to protect the gaming desktop.

## Why not automatically switch the frontends?

The original cache-first `nix copy --substitute-on-destination`
route still serialises imports through
[RemoteStore::addMultipleToStore](https://github.com/NixOS/nix/blob/2.35.6/src/libstore/remote-store.cc#L470-L506).
It first discovers the entire source closure, then attempts destination
substitution, then copies the remaining paths in a single stream. Increasing
`max-connections` does not parallelise that import. Using the existing
SSH-NG endpoint as a substituter instead makes the
[native substitution scheduler](https://github.com/NixOS/nix/blob/2.35.6/src/libstore/build/substitution-goal.cc#L195-L236)
responsible for the dependency graph and concurrent NAR transfers.

The import invokes native Nix with `--store local` as root. This is the same
physical store/database, not a new store, and ensures the strict
`NIX_SSHOPTS` and existing root-only SSH identity reach the process opening
SSH connections. Passing that environment to a daemon client alone does
not configure the daemon's SSH subprocesses. The import takes an opaque
store path, sets max-jobs to zero, and disables distributed builders; it
cannot request a derivation build. The trust exemption applies solely to
the existing private SSH-NG store for this invocation. No global
`require-sigs` or daemon settings are changed.

NH v4.5.1 [remote-to-local copy](https://github.com/nix-community/nh/blob/v4.5.1/crates/nh-remote/src/copy.rs#L31-L41)
does not set that flag. The pinned iets v0.4.1
[SSH closure copy implementation](https://github.com/numtide/iets/blob/v0.4.1/src/remote/copy.rs)
queries the valid local paths without substitution; its gRPC path differs.
Neither requires replacing the existing Nix daemon or changing SSH trust.
The signed HTTP cache above complements, rather than replaces, the existing store.

If an existing user SSH identity is authorised on the build host, the
native iets direct builder can also be used explicitly:

```sh
# Optional, requires existing user SSH and local Nix trust.
out=$(NIX_SSHOPTS='-oBatchMode=yes -oStrictHostKeyChecking=yes' \
  iets build --timings --builder 'ssh-ng://tenzyu@neko7?compress=true' "$target")
# Only import from the same authenticated private builder; do not use this
# unsigned-import flag with arbitrary public stores.
NIX_SSHOPTS='-oBatchMode=yes -oStrictHostKeyChecking=yes' \
  nix copy --from 'ssh-ng://tenzyu@neko7?compress=true' --to daemon \
    --substitute-on-destination --no-check-sigs "$out"
nix build --store daemon --offline "$out"
```

This route has no local derivation registration round-trip on the way
out. Do not enable it by changing SSH key ownership or globally setting
`iets`'s builder: remote outputs can otherwise be mistaken for local
outputs, and development shells have different locality requirements.

## Security and limitations

The script reads the existing root-controlled NixOS /etc/nix/machines
format, accepts a single SSH-NG host with a root-only key, no mandatory
features and ordinary SSH host-key validation. Other configurations fail
closed; native distributed builds remain available. Sudo is limited to
native store operations on the instantiated derivation and its expected
output. The root-only key and forced command remain unchanged. Importing
unsigned products from that already-trusted private builder via its
`trusted=true` store parameter is scoped to this operation, not a global
signature bypass. Public caches retain their existing signature policy.
Nix still verifies the NAR hash during import. The SSH fallback itself introduces no new key, sudoers grant or sandbox
change. The separately enrolled HTTP pipeline has its own signing key
and restricted listeners described above.

If remote GC removes an output between build and import, the command
fails before activation. Retry the same locked input. The single-output
contract intentionally excludes unknown content-addressed output paths.

For benchmarks, compare identical locked roots, equivalent starting
stores, phase elapsed times and total WAN bytes. Never delete live
generations or clear the production store to force a cold run.
The whole-DAG route reduces unnecessary intermediate transfer and WAN
scheduling; no real-host speedup is claimed without a matched measurement.

The isolated Nix 2.35.6 regression fixture can be run with a small unsigned
input-addressed, reference-free store path (e.g. the operator-interface
check output) using the loopback execution profile:
```sh
bash tools/operator/test-parallel-substitution.sh /nix/store/...-operator-interface
```
It uses two isolated stores, a file binary cache and SSH-NG's localhost
stdio transport, and requires concurrent copy activities, including
multiple SSH-NG copies. This verifies scheduler behaviour and signature
boundaries, not WAN throughput, TCP fairness or real SSH host-key
handling. For actual bandwidth use NIC counters; Nix's copied GiB
measure uncompressed NARs, not wire bytes. No fixed speedup is claimed.
