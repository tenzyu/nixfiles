# Configuration ownership

Choose the owner with [ADR 0005](../adr/0005-configuration-ownership.md). Run `just contracts` to inspect evaluated cross-layer contracts and `just check architecture` to check dependency direction, cycles and forwarded check ownership against [layers.toml](../../../layers.toml).

## Discovery and scope

- Keep a simple feature in `modules/features/<name>.nix`. Use `<name>/default.nix` for multiple files. Declare host selections in `configuration.nix`. The framework loads optional `hardware-configuration.nix` and public `system/*.nix` into that NixOS configuration. It applies public `home/*.nix` to the host’s enabled managed users. Put flake-level host metadata in optional `meta.nix`.
- Outside hosts, [discovery](../../../modules/default.nix) recurses through public Nix files. Prefix explicitly imported helpers with `_`. Each private directory in a recursive import root needs a regular sibling `<owner>.nix` or `default.nix`. The prefix controls discovery only. Keep data beside consumers and shared helpers with the domain defining their contract.
- Use native deferred account and user profile modules. Add a system counterpart only when a user choice requires system-wide behavior. Declare package exceptions with the feature.

Preserve disabled alternatives and native priorities. Use `lib.mkAfter` for required ordering and [disjoint composition](../../../public/lib/composition.nix) for separately owned plain values. [Inspect](../playbooks/inspect.md) winning definitions. Check firewall, Serve routes and provider state separately from endpoint registration.
