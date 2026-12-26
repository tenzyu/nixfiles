# Change a host's explicit feature selection

1. Identify the [owner](../adr/0005-configuration-ownership.md). Find the host and user in [the host declarations](../../modules/hosts/). Trace the setting through [its owners](../memory/architecture.md).
2. Compare [effective options and derivations](inspect.md) before and after the edit. Run [the affected checks](ci-validation.md).
3. **Request approval for operational effects.** Explicitly identify restarts, data movement, credentials, public access and rollback preconditions. Obtain approval before you run `nixos-rebuild test` or `nixos-rebuild switch`. A generation rollback does not restore mutable data.

The precise projection semantics are in [Architecture](../memory/architecture.md); permanent non-goals and acceptance constraints in [Decisions](../memory/decisions.md).
