# Configuration ownership

## Where a change belongs

Apply [ADR 0005](../adr/0005-configuration-ownership.md) to the setting an adapter writes.

- Machine choices include [neko5](../../../modules/hosts/neko5/configuration.nix) and its [audio policy](../../../modules/hosts/neko5/audio/).
- Remote builds span [Client](../../../modules/hosts/neko5/nix/remote-builds.nix) and [restricted builder access](../../../modules/hosts/neko7/nix/neko5.nix).
- [Jay](../../../modules/features/desktop/jay/default.nix) owns [rendering checks](../../../modules/features/desktop/jay/checks.nix). Compare [Jay clipboard binding](../../../modules/features/desktop/jay/integrations/cclip.nix) with [Herdr clipboard fallback](../../../modules/features/development/herdr/integrations/jay.nix).
- Persistence spans [Personal files](../../../modules/hosts/neko5/storage/home.nix), [application state](../../../modules/features/desktop/firefox.nix), [Service claim](../../../modules/features/networking/iwd.nix), [inventory](../../../modules/features/system/_preservation.nix) and [mounts and recovery](../../../modules/hosts/neko5/storage/ephemeral-root.nix).
- Compare workload and package ownership in [Immich guest](../../../modules/workloads/immich.nix) and [Aviary recipe](../../../pkgs/aviary/package.nix).
- Framework assembly includes [Account and native user profile projection](../../../modules/framework/configurations.nix).
- Cross-owner checks include [Host policy](../../../modules/checks/host-policy.nix), [Preservation](../../../modules/hosts/neko5/storage/checks.nix) and [recovery VM](../../../modules/hosts/neko5/storage/vm.nix).

### Feature entry points

Use one file with optional `<name>.checks.nix`, or group modules in `<name>/` under `default.nix`. Recursive discovery loads `<name>/integrations/` after base features. Order runtime-sensitive lists explicitly. Preserve disabled branches.

### Host entry points

[Module discovery](../../../modules/default.nix) loads only the required regular `hosts/<name>/configuration.nix`. Only `hardware-configuration.nix` may accompany `configuration.nix` at the root. Keep simple choices there. Import distinct concerns such as `kernel/` or `storage/` explicitly at flake, NixOS or user profile scope. Move reusable behavior to features, keeping selections and machine values local.

### Private inputs

Outside hosts, discovery recurses through public Nix files. Name explicitly imported helpers for consumers with prefix `_`, as in [SSH state](../../../modules/features/networking/_ssh-state.nix). Each `_<owner>/` requires a regular sibling `<owner>.nix`, as with [compute-host.nix](../../../modules/checks/compute-host.nix) and [`_compute-host/`](../../../modules/checks/_compute-host/). `_` controls discovery only. Keep shared helpers with the domain defining their contract ([game servers](../../../modules/features/game-servers/)) and data beside consumers.

A system counterpart makes user choices system-wide. Register one only when required.

Use native deferred account and user profile modules. For unexpected settings, [inspect the winning definitions](../playbooks/inspect.md). Check [selection priorities](../adr/0001-canonical-feature-semantics.md) and [configuration cases](../../../tests/framework/configurations.nix).

Features declare package exceptions. [Policy tests](../../../tests/framework/policies.nix) cover their union across scopes. Native modules can change Nixpkgs policy.

Use [named disjoint composition](../../../lib/composition.nix) for separately owned plain values like Jay shortcuts. Attribute updates overwrite whole keys. Merge module options natively. See [Collision and provenance cases](../../../tests/framework/shared.nix).

## Host networking

Use native listeners for complete endpoints and the host's [network declaration](../../../modules/hosts/neko7/network/endpoints.nix) for shared ones. [Network checks](../../../modules/checks/networking.nix) and [T3 checks](../../../modules/features/development/t3code/checks.nix) share port overrides to verify consumers.

Registration grants no ingress. Check firewall, Serve routes and provider state separately. Dashboard SSH client ports can differ from remote listeners.
