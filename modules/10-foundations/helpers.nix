{lib, ...}: let
  features = import ./feature-selection.lib.nix {inherit lib;};
  users = import ./user-selection.lib.nix {inherit lib features;};
in {
  # Preserve the exported flake.lib.helpers and specialArgs.helpers API.
  config.flake.lib.helpers = features // {
    inherit (users) usersWithFeature userNamesWithFeature mapUsersWithFeature;
    composition = import ./composition.lib.nix {inherit lib;};
  };
}
