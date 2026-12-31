# Adding a compute host

1. Select the production NixOS configuration with `computeProducer` in the [host configuration](../../../modules/hosts/neko7/configuration.nix). Keep deployed names pinned in the [host identity](../../../modules/hosts/neko7/network/identity.json) when changing the producer.
2. Allocate distinct guest names, service units, roots and signing identities. Inventory consumers with `just impact` and `just retire`. Keep trust pins, data paths and recovery commands until each consumer passes its checks.
3. Compare `just diff-config`, cache signatures, guest readiness and T3 clients. Switch one consumer at a time with approval. Restore its previous target on failure. Remove aliases after repository searches and live observations show no remaining users.
