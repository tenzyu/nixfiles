# Managed user selection

A managed user can leave a choice to Home Manager (`null`) or make an explicit choice (`true` or `false`). Converting `null` to `false` would turn off features that Home Manager enables by default.

NixOS resolves the selection before [projection](../../modules/_internal/configurations/materializers/home-manager.nix). Its priority stops at that boundary. See the [priority and conflict cases](../../tests/framework/configurations.nix).

Use a default for optional preferences. Require a dependency only when the feature cannot work without it.
