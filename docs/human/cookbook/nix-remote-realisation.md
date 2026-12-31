# Whole-DAG remote realisation

The remote store schedules builds. Clients import only runtime closures.

## System operations

On a configured host, run from the checkout.

~~~sh
just plan
just build
~~~

After activation approval, choose one command.

~~~sh
just switch
just boot
just switch nix
~~~

Host and builder select the route. Daily recipes default to iets. Select
native Nix explicitly. Failures stop without fallback.

If iets reports that pure evaluation forbids access to the local
`agent-harness` Git input, try `just plan nix` for a pure native evaluation.
To allow local reads for a trusted checkout, run `just plan --impure`.
After approval, use `just switch --impure` or `just switch nix --impure`.
`just switch -- --impure` also works.
`just build` and `just boot` also accept `--impure`. The input still needs
the revision pinned in `flake.lock`.

`iets eval-jobs` registers locked derivations and sources. Before NH activation the
[adapter](../../../modules/ops/system/os.sh) verifies identity, local validity and
the result GC root. Cancellation blocks new phases only. Activation and independent daemon work can continue.

ROM preserves prompts and failure transcripts. For native output use
`NIXFILES_VERBOSE=1 just switch` or explicit NH confirmation or elevation
settings. See [just commands](operator-interface.md).

### Reuse after builder GC

After verified import, neko5 sends only the path to neko7.
`/var/lib/nixbuilder/neko5` indirectly roots the latest successful result,
including recovery and generated configuration, without pinning all inputs.
Uncommitted builds qualify. Skipped or failed activation preserves retention.
Local hits skip SSH.

Retention warnings leave local results usable. The [restricted command](nix-trust-boundary.md)
requires updated neko7. After an approved builder switch and the next remote
system build, compare neko7's `sudo readlink /var/lib/nixbuilder/neko5` with
the printed neko5 path.

### Remote host telemetry

After approval deploy neko7, then update neko5 for patched ROM.
The first switch may show only final data. Later switches show live samples.
Native verbose output stays unchanged.

Interactive `nixfiles-build-telemetry-v1` is read-only and uses the restricted key.
SSH forces the daemon except for telemetry and retention. Shells, forwarding
and PTYs remain forbidden. Telemetry needs no listener, permanent monitor
or access to private key contents.

If partial lines or terminal size hide ROM's footer, check the transcript.

- After authentication, one-second samples cover aggregate peer CPU and uplink.
  RX/TX Mbps and cumulative received bytes include overhead and unrelated traffic.
  Busy CPU excludes idle, I/O wait and steal. Summaries cover sampled time only.
- Remote HTTP(S) rates use body bytes and event arrival times per activity
  (`actFileTransfer`, `resProgress`). They exclude SSH-NG copies, can mix hosts
  and cannot establish NAR size or NIC or process traffic. Resets flag partial
  retries. High-water counts exclude retransmits. Missing progress means unknown.

Telemetry failures alone cannot fail builds or activation. HTTP observations
survive SSH sampling loss. ROM flags partial samples, refreshes each second
and discards data over four seconds old regardless of queue delays.

For missing output or native failure check disk space, I/O and native stderr
under `$XDG_STATE_HOME/nixfiles/operator` (state default `~/.local/state`).
Only fully observed success removes this private journal. A stalled or dead
ROM loses that phase's display without blocking builds. Native status prevails.

To realise a package or system without activation, run

~~~sh
target=.#nixosConfigurations.neko5.config.system.build.toplevel
just remote-plan "$target"
just remote-realise "$target"
~~~

`remote-realise` defaults to native Nix. For iets use `--iets` with the
[adapter](../../../modules/ops/system/remote-realise.sh). See [parity limits](../../agent/playbooks/iets.md).
Supply one flake installable or instantiated derivation and optionally
an output (default `out`). Planning may instantiate or fetch sources only.

Valid local outputs skip build and transfer. Otherwise SSH-NG schedules
within daemon capacity. Parallel substitution tries signed caches first,
then the authenticated builder for this invocation only.

### Remote cache discovery and GitHub release recovery

Cold system builds request the Zen image and modules first over SSH-NG only when the target directly depends on exactly one Zen derivation.
The [main producer](ci-cache.md#private-ci-binary-cache) retains the daily
kernel. Recovery uses ordinary stock nixpkgs Zen substitution. Derivations
set make parallelism because SSH-NG omits client SetOptions.

For remote curl 403s, [recovery](../../../modules/ops/system/recovery.py) matches
graph members with one flat SHA-256 GitHub release output. It reuses valid
local files or fetches and verifies locally. Optional CLI fallback needs
`gh auth login --hostname github.com`. Tokens never enter derivations or SSH.
Only exact paths transfer. One retry uses the same target. Failed recovery
preserves build failure and blocks activation.

## Signed HTTP cache

Restrict the [neko7 MagicDNS endpoint](../../../modules/hosts/neko7/meta.nix)
to the Tailnet by ACL. Never use Funnel. See the [cache feature](../../../modules/features/nix-cache/default.nix)
for Harmonia, selector4nix and enrollment.

Selector4nix races narinfo queries without changing signatures. Native Nix
downloads and verifies. Public caches and Harmonia remain direct fallbacks.
The dashboard cannot measure WAN bytes. Keep range streaming disabled for
compressed multi-object scheduling. Partial Harmonia responses omit zstd.
The pinned NAR proxy omits Accept-Encoding.

### First deployment and enrollment

Activate neko7 first from a recovery-capable console. Retrieve only the
new generation's public key by authenticated console or SSH.

~~~sh
just cache-key
~~~

Never use unsigned HTTP for the key. Securely back up the root-only secret
outside the store in `/var/lib/nix-cache-signing`. Rotate keys explicitly.

Activate the neko5 client generation. With Nix idle, enroll on neko5.

~~~sh
just cache-trust 'neko7-cache-1:REPLACE_WITH_VERIFIED_PUBLIC_KEY'
~~~

Enrollment atomically saves the verified key and optional topology include,
starts and checks the resolver, then restarts the daemon. Activation alone
adds no substituter dependency and preserves enrollment.

After upgrading, reenroll once with the same verified key before port
changes. Unknown records and mismatches fail.

Change topology only with Nix idle. The generation's include triggers daemon
restarts. Rollback without it retains the key and public and SSH-NG providers.
Private HTTP resumes when the include returns.

### Observe and recover

~~~sh
nix config show | grep -E '^(substituters|trusted-public-keys|require-sigs) ='
systemctl status selector4nix.service
~~~

Find dashboard and cache endpoints in active substituters and selector settings. After server
GC, refresh stale positive narinfo and retry or disable enrollment. NAR
failover is uncertain. Failed imports block activation. If enrollment stopped
before daemon restart, rerun with Nix idle and the same verified key.

With Nix idle, disable private HTTP while keeping the key.

~~~sh
sudo mv /var/lib/nix-cache-client/nix.conf /var/lib/nix-cache-client/nix.conf.disabled
sudo systemctl stop selector4nix.service
sudo systemctl restart nix-daemon.service
~~~

To re-enable, restore the same include and restart both services.
Never bypass signature checks after a signature failure.

## Trust and verification boundaries

Trust only authenticated private builders, never unsigned public caches.
The adapter requires root-controlled `/etc/nix/machines`, one SSH-NG builder, a root-only key
and strict host-key checks. Native distributed builds remain available.

The operator evaluates. Root imports an opaque path with native Nix and
builds disabled locally and remotely. `--store local` bypasses the daemon
to preserve strict SSH options. Global `require-sigs` and NAR hash checks remain.

[Native substitution goals](https://github.com/NixOS/nix/blob/2.35.6/src/libstore/build/substitution-goal.cc)
avoid serial `RemoteStore::addMultipleToStore` copies and redundant transfers.
Nix, NH and iets reuse the closure. GC races or unknown output identity
block activation.

[Validation](../../agent/playbooks/ci-validation.md) covers listener, firewall,
enrollment, endpoint changes and key mismatches. Loopback uses pinned
binaries. Fixtures simulate activation and privilege adapters. Verify Tailnet
throughput, SSH trust, physical activation and interaction live. Compare
phase times and NIC bytes for identical locked roots and equivalent stores.
Never delete live generations for cold tests.
