{
  homeFeatureOptionsModule,
  homeModuleList,
  embeddedHomeFeatures,
  enabledUsers,
}: selectedUsers: {
  config,
  lib,
  helpers,
  ...
}: let
  users = enabledUsers config.local.users;
in {
  config.home-manager = {
    useGlobalPkgs = true;
    useUserPackages = true;
    backupFileExtension = "hm-backup";

    extraSpecialArgs = {
      inherit helpers;
    };

    sharedModules =
      [
        homeFeatureOptionsModule
      ]
      ++ homeModuleList;

    users =
      lib.mapAttrs
      (
        userName: user: {
          imports = [
            {
              local.user.email = user.context.email;

              local.context = {
                flakePath = config.local.context.flakePath;
                hostName = config.local.context.hostName;
                nixosConfigurationName = config.local.context.nixosConfigurationName;
                homeConfigurationName = "${userName}@${config.local.context.nixosConfigurationName}";
              };

              # Respect host explicit false without converting implicit native false into
              # an HM false definition.
              local.features =
                embeddedHomeFeatures
                (selectedUsers.${userName}.features or {})
                user.features;

              programs.home-manager.enable = lib.mkDefault true;
              xdg.enable = lib.mkDefault true;
              home.preferXdgDirectories = lib.mkDefault true;
              home.stateVersion = lib.mkDefault user.context.homeStateVersion;
            }
          ];
        }
      )
      users;
  };
}
