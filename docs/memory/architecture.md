# Configuration ownership

Use host modules for machine identity and feature selection. Put reusable settings in [features](../../modules/50-features/) and effects that require two features in [integrations](../../modules/60-integrations/). A system counterpart gives a user selection system-wide consequences. Register one only when the application needs a system capability.

Use native deferred modules for account and Home Manager settings. For a missing or unexpected setting, [inspect the winning definitions](../cookbook/inspect.md). See [selection priorities](../adr/0001-canonical-feature-semantics.md) and the [configuration cases](../../tests/framework/configurations.nix).

Declare package exceptions with their feature. [Policy tests](../../tests/framework/policies.nix) cover the union across scopes. Native modules can still change Nixpkgs policy.

Reserve [named disjoint composition](../../lib/composition.nix) for plain values with separate owners, such as Jay shortcuts. Attribute set updates overwrite entire keys. Use native option merging for module definitions. [Collision and provenance cases](../../tests/framework/shared.nix)

## Host networking

Use the native listener option when it defines the entire endpoint. For shared endpoints, use the host’s [network declaration](../../modules/00-hosts/neko7/network.nix). [Network checks](../../modules/10-foundations/networking-check.nix) vary ports and observe consumers.

Endpoint registration grants no ingress permission. Check the firewall, Serve routes and provider state separately. Dashboard links use SSH client ports, which can differ from remote listener ports.
