# Managed user selection

Managed users delegate to Home Manager with `null`. Mapping it to `false` disables default-on features. Preserve explicit `true` and `false`.

NixOS resolves choices before [projection](../../../modules/framework/_configurations/users.nix), where its priority ends. See [priority and conflict cases](../../../tests/framework/configurations.nix).

Default optional preferences. Require only indispensable dependencies.
