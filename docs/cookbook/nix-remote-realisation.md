# Whole-DAG remote realisation

The remote store schedules the build. The client imports only the runtime closure.

## System operations

From the checkout on a configured host:

~~~sh
just plan
just build
~~~

After activation approval, choose one of these commands.

~~~sh
just switch
just boot
just switch nix
~~~

The host and configured builder select the execution route. The daily
recipes default to iets; native Nix is explicitly selectable. There is no
fallback after a failed phase. For remote system builds, `iets eval-jobs` evaluates the locked flake
and registers the selected derivation and sources in one pass.
The operator verifies the exact output
identity, local store validity and result GC root before handing the path
to NH for activation. Cancellation prevents new phase admission, not
rollback of an already-started activation or independent daemon work.

Interactive progress delegates native activities to ROM. Authentication and
NH own their respective prompts; known successful activation housekeeping
is filtered without suppressing failure transcripts. Use
`NIXFILES_VERBOSE=1 just switch` for native output. Explicit NH confirmation
or elevation settings retain native presentation. See the
[just commands](operator-interface.md) and [adapter](../../tools/operator/os.sh).

### Reuse after builder GC

After importing and verifying a new neko5 system, the adapter asks neko7
to retain it at `/var/lib/nixbuilder/neko5`. The single indirect GC root
tracks the last successful remote build and import, even for an uncommitted
checkout or a build without activation. A local hit skips SSH. The reference
keeps the runtime closure, including recovery and generated configuration,
without pinning every build input. A failed activation does not roll it back.

The [restricted command](nix-trust-boundary.md) requires the updated neko7
configuration. A retention warning leaves the verified local result usable.
After an approved builder switch, check `sudo readlink /var/lib/nixbuilder/neko5`
on neko7 after the next remote system build. Compare it with the exact output
printed by the corresponding build on neko5. The request only sends the store path. No closure upload is needed.

### Remote host telemetry

During interactive remote realisation, the existing restricted builder key
can request the exact read-only command `nixfiles-build-telemetry-v1`.
Outside telemetry and retention, SSH requests retain the forced Nix daemon command. Shell access,
forwarding and PTY allocation remain prohibited. No new listener or
always-on monitoring process is needed.

Native stderr is appended directly to a private operation journal under
`$XDG_STATE_HOME/nixfiles/operator` (default `~/.local/state`). The adapter
reads bounded batches and offers them to a nonblocking ROM pipe with a
1 MiB capacity. A slow or dead ROM retires its entire projection rather
than throttling the producer or dropping individual activity records into
a misleading DAG. The native journal survives observer loss or native
failure; successful, fully observed operations remove it. Storage I/O and
available space remain real resource limits. Authentication and NH receive
the inherited terminal only after the ordered phase handshake; native
execution status is authoritative. ROM receives the verified phase outcome
before EOF and cannot manufacture a failed build from diagnostic severity.

ROM reserves a single telemetry footer below the live graph and legend.
The host portion uses the peer's one-second aggregate CPU
and declared uplink NIC counters: RX/TX Mbps, CPU busy percentage and
cumulative received bytes. The sampler starts after authentication; the
final summary reports the actual sampled interval, not an inferred build
total. NIC counters include other host traffic and protocol overhead, not
just Nix downloads. CPU excludes idle, I/O wait and hypervisor steal time.
In addition, the Nix HTTP observation independently aggregates native
`actFileTransfer` / `resProgress` records for HTTP(S) downloads during the
remote phase, keyed by activity ID. It reports observed response-body
bytes and an event-arrival-time rate, not uncompressed NAR sizes,
SSH-NG copies, NIC bytes or a per-process network counter. Nix does not
tag each forwarded activity with its originating host, so the display is
phase-scoped, not proof that every byte originated on neko7. Retries
that reset an activity counter are marked partial; the high-water
observation does not count retransmitted bytes. Missing progress is
reported as unobserved, never assumed to be zero. Host SSH telemetry
failure does not suppress this independent Nix observation. The footer is
part of ROM's synchronized frame, not append-only logs. As with the graph,
it may yield to a partial producer line or an unusably small terminal;
the final observation remains in the normal transcript. Snapshot publication
has a one-second heartbeat even when values do not change; ROM independently
expires snapshots older than four seconds. A delayed host sample does not
become fresh simply because it was dequeued now.

Network interruption, an old server, malformed counters or unavailable
telemetry must not affect build or activation success. A partial sample
is labelled accordingly. No private key contents are read or transmitted.

Deploy the neko7 host configuration first, then update neko5 (which
installs the patched ROM). The first switch on an old client can show the
final observation without the live row; subsequent switches use the new
renderer. The native verbose mode remains unchanged.

For an explicit non-activating package or system realisation:

~~~sh
target=.#nixosConfigurations.neko5.config.system.build.toplevel
just remote-plan "$target"
just remote-realise "$target"
~~~

The generic remote-realise entrypoint defaults to native Nix; pass
`--iets` to the shell adapter for the alternative evaluator. It accepts a
single flake installable or instantiated derivation and an optional output
name (default `out`). Planning may instantiate derivations or fetch
sources, but does not activate or realise the final output.
The [iets guide](iets.md) describes its independent parity boundary.

The common boundary is an instantiated derivation and a static expected
output. The remote SSH-NG daemon builds the DAG with its own capacity
settings; the client uses Nix's ordinary parallel substitution scheduler.
Signed caches retain precedence over the authenticated private builder.
The private SSH-NG source is a per-invocation last-resort substituter, not
a new global trust exemption. Valid local outputs skip build and transfer.
See [remote adapter](../../tools/operator/remote-realise.sh) for the actual
transport and connection settings.

### Remote cache discovery and GitHub release recovery

For a cold system target, the adapter requests the direct Zen kernel
image and modules from the SSH-NG store before realising the system.
Nix resolves the remaining dependencies on the builder. The
[main producer](ci-validation.md#private-ci-binary-cache) retains the daily
kernel. The recovery specialisation selects stock nixpkgs Zen and uses
ordinary Nix substitution. Kernel make parallelism is set inside the derivation because SSH-NG
does not forward client SetOptions.

After a failed remote build, [recovery](../../tools/operator/recovery.py)
matches curl 403 diagnostics to graph members with a single flat SHA-256
GitHub release output. It reuses valid local files or attempts a local
hash-checked fetch, falling back to GitHub CLI when available. Authenticate
with `gh auth login --hostname github.com` for that fallback. The adapter
never injects a token into the derivation or SSH command. Only exact store
paths are copied before one retry of the same target. A failed recovery
preserves the build failure and prevents activation.

## Signed HTTP cache

The server endpoint belongs to [neko7 topology](../../modules/hosts/neko7/network/endpoints.nix).
The [cache feature](../../modules/features/nix/nix-cache.nix) owns the
Harmonia listener, socket activation, Tailnet-only ingress, signing
identity, selector4nix settings and active-generation enrollment commands.
The endpoint is a MagicDNS address, not permission to expose the port on
a public interface. Limit Tailnet access with the ACL; never use Funnel.

Selector4nix races narinfo queries and rewrites the NAR URL to the winning
upstream while retaining the signature. Native Nix remains the downloader
and verifier. Do not interpret the selector dashboard as a WAN byte meter.
The direct public caches and direct Harmonia remain fallback providers.
Range streaming stays disabled: Harmonia's partial responses omit zstd,
and the pinned selector implementation does not forward Accept-Encoding
when proxying NARs. Preserve compressed multi-object scheduling.

### First deployment and enrollment

Activate the server first from a recovery-capable console. With the new
generation active on neko7:

~~~sh
just cache-key
~~~

This prints only the public key. Obtain it via the authenticated console
or SSH, not unsigned HTTP. The signing service preserves its identity in
root-only `/var/lib/nix-cache-signing` outside the Nix store. Back up the
secret securely; a different key requires an explicit rotation.

After activating the client generation on neko5, with Nix idle:

~~~sh
just cache-trust 'neko7-cache-1:REPLACE_WITH_VERIFIED_PUBLIC_KEY'
~~~

Enrollment atomically records the verified key and an optional include of
the active-generation topology file. It starts the local resolver,
checks its endpoint and restarts the Nix daemon. Initial deployment
without enrollment adds no new substituter dependency. Repeating the
command with the same authenticated key upgrades an older enrollment
record without rotating its identity. Existing enrollments are not
automatically edited by activation. Do this once after upgrading before
changing cache ports. Unknown records and mismatched keys are rejected.

After that, topology follows the active generation rather than the
persistent key record. The generated include participates in the native
Nix daemon restart trigger; change topology with Nix idle. Rollback to a generation without the topology
file keeps the key and public/SSH-NG providers, but the private HTTP
route is unavailable until a generation providing the include is active.

### Observe and recover

~~~sh
nix config show | grep -E '^(substituters|trusted-public-keys|require-sigs) ='
systemctl status selector4nix.service
~~~

Read the active substituters and native selector settings to locate the
dashboard and cache endpoints. A stale positive narinfo after server GC
can cause an import failure; failover for a failed NAR is not guaranteed.
Retry with refreshed metadata or disable enrollment. No failed import is
activated. If enrollment stops before the daemon restart, rerun with the
same verified key when Nix is idle.

To disable private HTTP enrollment without losing the key, with Nix idle:

~~~sh
sudo mv /var/lib/nix-cache-client/nix.conf /var/lib/nix-cache-client/nix.conf.disabled
sudo systemctl stop selector4nix.service
sudo systemctl restart nix-daemon.service
~~~

Restore the same include and restart the services to re-enable it. Do not
bypass signature checking to recover from a failed signature.

## Trust and verification boundaries

The adapter accepts the existing root-controlled single-machine
`/etc/nix/machines` SSH-NG policy, root-only key and strict host-key
validation. Other configurations fail closed; native distributed builds
remain available. Evaluation happens as the operator, not root. The
import uses native Nix with `--store local` as root so the strict SSH
options reach the connections rather than being lost at the daemon
boundary. It takes an opaque store path and disables local and
distributed builds. The narrow private-store trust exemption does not
change global `require-sigs`; NAR hashes are still verified.

Using [native substitution goals](https://github.com/NixOS/nix/blob/2.35.6/src/libstore/build/substitution-goal.cc)
instead of `RemoteStore::addMultipleToStore` avoids serial closure copy
and redundant intermediate transfer. Native Nix, NH and iets can reuse
an imported closure. GC races or unknown output identity fail before
activation. Use only an authenticated private builder; never trust an
unsigned arbitrary public cache.

Use the [validation plan](ci-validation.md) to discover checks.
Cache checks evaluate actual listener, firewall and generated enrollment
artifacts, including mutated endpoint values and key mismatch rejection.
Loopback integration runs the pinned native release binaries; terminal
fixtures use synthetic activation/privilege adapters. Neither proves
live Tailnet throughput, SSH trust, physical activation or real-host UX.
Compare identical locked roots, equivalent starting stores, phase time
and NIC bytes. Do not delete live generations to force a cold benchmark.
