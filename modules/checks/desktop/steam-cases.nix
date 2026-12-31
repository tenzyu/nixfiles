{lib, ...}: {
  perSystem = {config, ...}: let
    desktopFixture = config.hostFixtures.desktop;
    inherit (desktopFixture) host user;
  in {
    frameworkSuites.configurations = {
      testSteamProjectsFromUserSelection = {
        expr = let
          os = host.config;
          withoutUser =
            (host.extendModules {
              modules = [{local.users.${user}.features.steam.enable = lib.mkForce false;}];
            }).config;
        in {
          systemWithoutUserSelection = withoutUser.local.features.steam.enable;
          userSelection = os.local.users.${user}.features.steam.enable;
          systemFeature = os.local.features.steam.enable;
          systemProgram = os.programs.steam.enable;
          homeFeature = os.local.profiles.${user}.local.features.steam.enable;
        };
        expected = {
          systemWithoutUserSelection = false;
          userSelection = true;
          systemFeature = true;
          systemProgram = true;
          homeFeature = true;
        };
      };

      testSteamDependencyRemainsSoftDefault = {
        expr = let
          off =
            (host.extendModules {
              modules = [{local.features.gaming-core.enable = false;}];
            }).config;
        in {
          system = host.config.local.features.gaming-core.enable;
          home = host.config.local.profiles.${user}.local.features.gaming-core.enable;
          hostHomeChoice = host.config.local.users.${user}.features.gaming-core.enable;
          explicitSystemOff = off.local.features.gaming-core.enable;
        };
        expected = {
          system = true;
          home = true;
          hostHomeChoice = null;
          explicitSystemOff = false;
        };
      };
    };
  };
}
