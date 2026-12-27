{lib, ...}: {
  perSystem = {desktopFixture, ...}: let
    inherit (desktopFixture) host user;
  in {
    frameworkSuites.native-policy = let
      isInstalled = name: packages: lib.any (pkg: lib.getName pkg == name) packages;
      parsecState = os: let
        home = os.home-manager.users.${user};
      in {
        enabled = home.local.features.parsec.enable;
        actor = home.home.username;
        activationUser = os.systemd.services."home-manager-${user}".serviceConfig.User;
        homeDirectory = home.home.homeDirectory;
        configAfter = home.home.activation ? parsecConfig;
        mappingAfter = home.home.activation ? parsecTouchpadGpmap;
        launcher = isInstalled "parsec-xwayland" home.home.packages;
        desktopEntry = home.xdg.desktopEntries ? parsec-xwayland;
        userUnit = home.systemd.user.services ? parsec;
      };
    in {
      testParsecLauncherFollowsEmbeddedHomeManagerSelection = {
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
                  home-manager.users.${user}.local.features.parsec.enable = lib.mkDefault true;
                }
              ];
            }).config;
        in {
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
        in {
          enabled =
            common
            // {
              enabled = true;
              configAfter = false;
              mappingAfter = false;
              launcher = true;
              desktopEntry = true;
            };
          disabled =
            common
            // {
              enabled = false;
              configAfter = false;
              mappingAfter = false;
              launcher = false;
              desktopEntry = false;
            };
        };
      };
    };
  };
}
