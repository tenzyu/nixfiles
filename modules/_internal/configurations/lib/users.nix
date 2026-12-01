{
  lib,
  featuresLib,
}: rec {
  inherit (import ./user-selection.nix {
    inherit lib;
    features = import ./feature-selection.nix {inherit lib;};
  }) enabledUsers;

  compactNixosUsers = users:
    lib.mapAttrs (name: user: {
      inherit (user) enable context;
      features = featuresLib.compactFeatureSet user.features;
    })
    users;
}
