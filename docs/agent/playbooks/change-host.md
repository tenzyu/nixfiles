# Change a host's feature selection

1. Locate the [host and user](../../../modules/hosts/). Trace [projection](../memory/architecture.md) to the [owner](../adr/0005-configuration-ownership.md). Check [state and access constraints](../memory/decisions.md).
2. Run `just feature graph FEATURE` and [compare effective settings](inspect.md) before and after the edit. Run `just check framework`, `just config diff` and [affected checks](ci-validation.md).
3. Report restarts, data movement, credentials, public access and rollback preconditions. Get approval before `nixos-rebuild test` or `nixos-rebuild switch`. Rolling back a generation cannot restore mutable data.

## Verify the neko7 QEMU guest

Run `just check framework.suites.configurations` for the [guest profile](../../../modules/features/qemu-guest-profile.nix). Verify the live agent handshake with the hypervisor separately. Persistent changes and reboots require approval.
