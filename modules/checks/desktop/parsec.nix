{lib, ...}: {
  perSystem = {config, ...}: let
    desktopFixture = config.hostFixtures.desktop;
    frameworkBase = config.frameworkTesting.frameworkBase;
    inherit (desktopFixture) user;
    host =
      (frameworkBase.extendModules {
        modules = [
          ../../features/parsec.nix
          {
            configurations.nixos.parsec-probe.module = {
              system.stateVersion = desktopFixture.host.config.system.stateVersion;
              local.users.${user}.accountModule.home = desktopFixture.hm.home.homeDirectory;
            };
          }
        ];
      }).config.flake.nixosConfigurations.parsec-probe;
  in {
    frameworkSuites.native-policy = let
      isInstalled = name: packages: lib.any (pkg: lib.getName pkg == name) packages;
      parsecState = os: let
        home = os.local.profiles.${user};
      in {
        enabled = home.local.features.parsec.enable;
        actor = home.home.username;
        activationUser = os.systemd.services."nixfiles-profile-${user}".serviceConfig.User;
        homeDirectory = home.home.homeDirectory;
        configManaged = home.xdg.configFile ? "parsec/config.txt";
        mappingManaged = home.xdg.configFile ? "parsec/touchpad_gpmap";
        launcher = isInstalled "parsec-xwayland" home.home.packages;
        desktopEntry = home.xdg.desktopEntries ? parsec-xwayland;
        userUnit = home.systemd.user.services ? parsec;
      };
    in {
      testParsecLauncherFollowsNativeProfileSelection = {
        expr = let
          enabledHost =
            (host.extendModules {
              modules = [{local.users.${user}.features.parsec.enable = lib.mkForce true;}];
            }).config;
          disabled =
            (host.extendModules {
              modules = [
                {
                  local.users.${user}.features.parsec.enable = lib.mkForce false;
                  local.profiles.${user}.local.features.parsec.enable = lib.mkDefault true;
                }
              ];
            }).config;
        in {
          desktop = parsecState desktopFixture.host.config;
          enabled = parsecState enabledHost;
          disabled = parsecState disabled;
        };
        expected = let
          common = {
            actor = user;
            activationUser = user;
            homeDirectory = desktopFixture.hm.home.homeDirectory;
            userUnit = false;
          };
        in rec {
          desktop =
            if desktopFixture.hm.local.features.parsec.enable
            then enabled
            else disabled;
          enabled =
            common
            // {
              enabled = true;
              configManaged = false;
              mappingManaged = false;
              launcher = true;
              desktopEntry = true;
            };
          disabled =
            common
            // {
              enabled = false;
              configManaged = false;
              mappingManaged = false;
              launcher = false;
              desktopEntry = false;
            };
        };
      };
    };
  };
}
