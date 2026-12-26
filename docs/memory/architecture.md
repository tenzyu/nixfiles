# Configuration ownership

## Where a change belongs

Choose by what would cause the code to change. The number of machines using it today does not decide ownership.

| Decision | Owner | Example |
| --- | --- | --- |
| Which features, peers and overrides does this machine select? | [Host configuration](../../modules/hosts/neko5/configuration.nix) | SplitCast peer and disabled features |
| What depends on this machine’s devices, disk, topology or deployment? | A named domain under that host | [USB policy](../../modules/hosts/neko5/usb/policy.nix), [network endpoints](../../modules/hosts/neko7/network/endpoints.nix) |
| What happens whenever a capability is enabled? | [Feature](../../modules/features/) in its domain | [Jay](../../modules/features/desktop/jay.nix) |
| What happens only when two capabilities meet? | The affected feature’s domain, in `integrations/` | [Jay’s cclip binding](../../modules/features/desktop/integrations/jay-cclip.nix) |
| What runs inside an image or guest? | [Workload](../../modules/workloads/) | [Immich](../../modules/workloads/immich.nix) |
| How do declarations become configurations? | [Framework](../../modules/framework/configurations.nix) | Account and Home Manager projection |
| What proves the contract? | [Checks](../../modules/checks/) register tests. [Tests](../../tests/) hold standalone fixtures. | [Preservation check](../../modules/checks/preservation.nix) and [VM](../../tests/hardware/neko5-state-vm.nix) |

### Host entry points

[Module discovery](../../modules/default.nix) loads only `hosts/<name>/configuration.nix` for each host.
Each host directory requires a regular `configuration.nix` file. The only other file
allowed at its root is `hardware-configuration.nix`. Keep one-line choices in the entry point.
Extract a file when a distinct hardware or deployment concern needs its own implementation.
Name its directory after the concern, such as `kernel/` or `storage/`. Import it at the
scope that consumes it (flake, NixOS or Home Manager). A new file alone has no effect.
If another machine could use the behavior unchanged, move the behavior to a feature
and keep the selection and machine-specific values here.

### Private inputs

Outside hosts, discovery loads public Nix files recursively. Prefix an explicitly imported
helper with `_` and name it for its consumer, such as [SSH state](../../modules/features/networking/_ssh-state.nix).
Group private inputs in `_<owner>/` beside the regular file `<owner>.nix`.
For example, [compute-host.nix](../../modules/checks/compute-host.nix) owns
[`_compute-host/`](../../modules/checks/_compute-host/). Discovery checks the sibling name and file type.
Keep helpers shared across a domain beside its modules, as in [game servers](../../modules/features/game-servers/).
Put non-Nix data beside its consumer.
The underscore controls discovery. It conveys no ownership by itself.
If a helper acquires another caller, keep it with the domain that defines its contract.

A system counterpart gives a user selection system-wide consequences. Register one only when the application needs a system capability.

Use native deferred modules for account and Home Manager settings. For a missing or unexpected setting, [inspect the winning definitions](../cookbook/inspect.md). See [selection priorities](../adr/0001-canonical-feature-semantics.md) and the [configuration cases](../../tests/framework/configurations.nix).

Declare package exceptions with their feature. [Policy tests](../../tests/framework/policies.nix) cover the union across scopes. Native modules can still change Nixpkgs policy.

Reserve [named disjoint composition](../../lib/composition.nix) for plain values with separate owners, such as Jay shortcuts. Attribute set updates overwrite entire keys. Use native option merging for module definitions. [Collision and provenance cases](../../tests/framework/shared.nix)

## Host networking

Use the native listener option when it defines the entire endpoint. For shared endpoints, use the host’s [network declaration](../../modules/hosts/neko7/network/endpoints.nix). [Network checks](../../modules/checks/networking.nix) vary ports and observe consumers.

Endpoint registration grants no ingress permission. Check the firewall, Serve routes and provider state separately. Dashboard links use SSH client ports, which can differ from remote listener ports.
