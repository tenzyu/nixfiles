# Configuration ownership

## Where a change belongs

[ADR 0005](../adr/0005-configuration-ownership.md) assigns a change to the
subject whose retirement would remove it. Follow these examples when adding
or removing a capability.

| Change | Example |
| --- | --- |
| Machine selection and hardware | [neko5](../../modules/hosts/neko5/configuration.nix) and its [audio policy](../../modules/hosts/neko5/audio/) |
| Remote build relationship | [Client](../../modules/hosts/neko5/nix/remote-builds.nix) and [restricted builder access](../../modules/hosts/neko7/nix/neko5.nix) |
| Feature behavior and its checks | [Jay](../../modules/features/desktop/jay/default.nix) and [rendering checks](../../modules/features/desktop/jay/checks.nix) |
| Adapter that writes another feature’s settings | [Jay clipboard binding](../../modules/features/desktop/jay/integrations/cclip.nix) and [Herdr clipboard fallback](../../modules/features/development/herdr/integrations/jay.nix) |
| System and home persistence | [Personal files](../../modules/hosts/neko5/storage/home.nix), [application state](../../modules/features/desktop/firefox.nix), [Service claim](../../modules/features/networking/iwd.nix), [inventory](../../modules/features/system/_preservation.nix), [mounts and recovery](../../modules/hosts/neko5/storage/ephemeral-root.nix) |
| Guest and package releases | [Immich guest](../../modules/workloads/immich.nix) and [Aviary recipe](../../pkgs/aviary/package.nix) |
| Configuration assembly | [Account and Home Manager projection](../../modules/framework/configurations.nix) |
| Cross-owner guarantees | [Host policy](../../modules/checks/host-policy.nix), [Preservation](../../modules/hosts/neko5/storage/checks.nix) and [recovery VM](../../modules/hosts/neko5/storage/vm.nix) |

### Feature entry points

Use a single file for a small capability. A companion `<name>.checks.nix`
can register its checks. When several modules need the same owner, group them
in `<name>/` with the main declaration in `default.nix`. Discovery loads
public files recursively, then loads `<name>/integrations/` after the base
features. Explicitly order list entries when runtime behavior depends on
their order. Keep branches for disabled features intact.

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
