# Configuration ownership

Start with the [host](../../modules/hosts/) to see which features a machine selects. Put reusable settings in [features](../../modules/features/) by domain. When two features interact, put the effect in the owning domain’s `integrations/` directory. For example, [Jay](../../modules/features/desktop/jay.nix) and its [cclip binding](../../modules/features/desktop/integrations/jay-cclip.nix) share the desktop directory. A system counterpart gives a user selection system-wide consequences. Register one only when the application needs a system capability.

[The module entry point](../../modules/default.nix) discovers Nix modules recursively. Put helpers and test fixtures under `_internal/` so only their callers import them. The [framework](../../modules/framework/configurations.nix) turns declarations into NixOS and Home Manager configurations. [Workloads](../../modules/workloads/) describe deployable services and images. [Checks](../../modules/checks/) verify behavior across modules.

Use native deferred modules for account and Home Manager settings. For a missing or unexpected setting, [inspect the winning definitions](../cookbook/inspect.md). See [selection priorities](../adr/0001-canonical-feature-semantics.md) and the [configuration cases](../../tests/framework/configurations.nix).

Declare package exceptions with their feature. [Policy tests](../../tests/framework/policies.nix) cover the union across scopes. Native modules can still change Nixpkgs policy.

Reserve [named disjoint composition](../../lib/composition.nix) for plain values with separate owners, such as Jay shortcuts. Attribute set updates overwrite entire keys. Use native option merging for module definitions. [Collision and provenance cases](../../tests/framework/shared.nix)

## Host networking

Use the native listener option when it defines the entire endpoint. For shared endpoints, use the host’s [network declaration](../../modules/hosts/neko7/network.nix). [Network checks](../../modules/checks/networking.nix) vary ports and observe consumers.

Endpoint registration grants no ingress permission. Check the firewall, Serve routes and provider state separately. Dashboard links use SSH client ports, which can differ from remote listener ports.
