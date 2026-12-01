{lib, ...}: let
  features = import ../_internal/configurations/lib/feature-selection.nix {inherit lib;};
  users = import ../_internal/configurations/lib/user-selection.nix {inherit lib features;};
in {
  # Preserve the exported flake.lib.helpers and specialArgs.helpers API.
  config.flake.lib.helpers = features // {
    inherit (users) usersWithFeature userNamesWithFeature mapUsersWithFeature;
    composition = import ../_internal/configurations/lib/composition.nix {inherit lib;};
  };
}
