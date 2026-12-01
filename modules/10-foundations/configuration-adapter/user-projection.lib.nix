{
  lib,
  featuresLib,
}: rec {
  inherit (import ../user-selection.lib.nix {
    inherit lib;
    features = import ../feature-selection.lib.nix {inherit lib;};
  }) enabledUsers;

  compactNixosUsers = users:
    lib.mapAttrs (name: user: {
      inherit (user) enable context;
      features = featuresLib.compactFeatureSet user.features;
    } // lib.optionalAttrs ((user.home or {}) != {}) {
      inherit (user) home;
    })
    users;
}
