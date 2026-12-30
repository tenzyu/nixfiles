# Adding a compute host

1. Keep deployed names pinned in the [host identity](../../../modules/hosts/neko7/network/identity.json). Separate role selection from persistent names before registering another producer.
2. Allocate distinct guest names, service units, roots and signing identities. Inventory consumers with `just impact` and `just retire`. Keep existing trust pins, data paths and recovery commands until migration is verified.
3. Compare `just diff-config`, cache signatures, guest readiness and T3 clients. Switch one consumer at a time with approval. Restore its previous target on failure. Retire aliases only after references and live use reach zero.
