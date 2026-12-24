# Shell safety fixtures

Run `nix build -L --no-link .#checks.x86_64-linux.safety-shell`. The [runner](../../assets/safety/shell/test-operations.sh) defines the fault cases and expected filesystem effects.

This suite exercises namespace changes at controlled points. Coverage excludes adversarial races against the trusted parent and stage entry, real cross-mount and ENOSPC setups, power loss, host acceptance, and cross-language contention. The fixture IDs describe evidence for this Bash implementation.
