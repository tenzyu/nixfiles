# Whole-DAG remote realisation

Optimise time to an identical locally usable output and minimise total
network traffic, not individual package build times. A slow client WAN
makes per-derivation remote scheduling and intermediate output transfers
expensive. In the December 13 neko5 upgrade, the Nix and raw NAR
throughputs were about 20–30 Mbps. Many small derivation names appeared
on both hosts. Build-log mtimes are not individual build timings.

## Daily system operations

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
The script verifies the returned system path and result link before
passing that path to NH. It never activates a previously saved result
after a failed build. NH owns generation/specialisation handling.
No global changes are made to Nix, NH, or iets command semantics. Normal activation
output hides known successful systemd-run housekeeping messages while
preserving the package diff, unit changes, warnings and other output.
A nonzero activation exits with the failure status and prints its full
transcript. Set `NIXFILES_VERBOSE=1 just switch` (or `boot`) to see the
unfiltered native output. Explicit NH confirmation or elevation settings
also bypass the filter to preserve interactive prompts.
Long-running evaluation, build and import phases print a start marker,
native progress where available, and a waiting/elapsed message every 15
seconds. Waiting means the command has not returned; it is not a transfer
counter or proof that the daemon is making progress. Import can be silent
while traversing the remote closure and querying caches. Native Nix's
progress bar reports actual paths and bytes once available. Detailed iets
timings are enabled by `NIXFILES_VERBOSE=1`; overall phase timings always
remain visible.
If `just` is not yet installed, bootstrap from the checkout with
`bash tools/operator/os.sh switch` (or `build`, `boot`, `plan`).
The existing NH feature installs just in subsequent generations.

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
substitute sources even with `--plan`. The production default remains
Nix's evaluator. Check native/iets derivation identity before using the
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
Neither is a reason to replace the existing Nix daemon, change global
SSH trust, or introduce a second binary-cache service.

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
Nix still verifies the NAR hash during import. No key, sudoers grant,
network listener, sandbox change, or cache service is introduced.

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
