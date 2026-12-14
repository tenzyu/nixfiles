{
  homeBaseModule,
  homeModuleList,
  compactFeatureSet,
  enabledUsers,
}: configurationName: {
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
      inherit helpers configurationName;
    };

    sharedModules =
      [
        homeBaseModule
      ]
      ++ homeModuleList;

    users =
      lib.mapAttrs
      (
        userName: user: {
          imports = [
            user.homeModule
            {
              local.context.flakePath = config.local.context.flakePath;
              local.features = compactFeatureSet user.features;
            }
          ];
        }
      )
      users;
  };
}
