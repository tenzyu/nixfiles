{
  config,
  lib,
  ...
}: let
  inherit (config.local.features.ephemeral-btrfs) enable loginUser;
  profile = config.local.profiles.${loginUser} or null;
in {
  # Managed links inside preserved application directories survive the root reset.
  preservation.preserveAt.nixfiles-profile = lib.mkIf (enable && profile != null) {
    persistentStoragePath = "/persist";
    users.${loginUser}.directories = [
      {
        directory = lib.removePrefix "${profile.home.homeDirectory}/" profile.home.profileStateDirectory;
        mode = "0700";
      }
    ];
  };
}
