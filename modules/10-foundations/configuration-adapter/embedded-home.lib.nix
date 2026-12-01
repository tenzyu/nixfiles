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
              local =
                assert lib.assertMsg
                  (!(user.home ? user) && !(user.home ? context))
                  "Embedded home settings cannot replace user identity or context";
                user.home;
            }
            {
              local.user = {
                name = userName;
                inherit (user.context) email homeDirectory;
                stateVersion = user.context.homeStateVersion;
              };

              local.context = {
                flakePath = config.local.context.flakePath;
                hostName = config.local.context.hostName;
                nixosConfigurationName = config.local.context.nixosConfigurationName;
                homeConfigurationName = "${userName}@${config.local.context.nixosConfigurationName}";
                embeddedInNixOS = true;
              };

              # Respect host explicit false without converting implicit native false into
              # an HM false definition.
              local.features =
                embeddedHomeFeatures
                (selectedUsers.${userName}.features or {})
                user.features;

              home.username = lib.mkDefault userName;
              home.homeDirectory = lib.mkDefault user.context.homeDirectory;
              home.stateVersion = lib.mkDefault user.context.homeStateVersion;
            }
          ];
        }
      )
      users;
  };
}
