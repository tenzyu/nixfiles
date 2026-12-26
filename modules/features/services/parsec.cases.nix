{
  lib,
  self,
  ...
}: {
  perSystem = {leafFixture, ...}: {
    frameworkSuites.native-policy = let
      neko5 = self.nixosConfigurations.neko5;
      isInstalled = name: packages: lib.any (pkg: lib.getName pkg == name) packages;
      parsecState = host: let
        home = host.home-manager.users.tenzyu;
      in {
        enabled = home.local.features.parsec.enable;
        actor = home.home.username;
        activationUser = host.systemd.services.home-manager-tenzyu.serviceConfig.User;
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
            (neko5.extendModules {
              modules = [{local.users.tenzyu.features.parsec.enable = lib.mkForce true;}];
            }).config;
          disabled =
            (neko5.extendModules {
              modules = [
                {
                  local.users.tenzyu.features.parsec.enable = lib.mkForce false;
                  home-manager.users.tenzyu.local.features.parsec.enable = lib.mkDefault true;
                }
              ];
            }).config;
        in {
          enabled = parsecState enabledHost;
          disabled = parsecState disabled;
        };
        expected = let
          common = {
            actor = "tenzyu";
            activationUser = "tenzyu";
            homeDirectory = "/home/tenzyu";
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
    frameworkSuites.leaf.parsec = let
      inherit (leafFixture) hm has homeOff homePolicy offPkg;
      homeOn = hm ["parsec"] {};
      onPkg = name: has name homeOn.home.packages;
    in {
      expr = {
        launcher = onPkg "parsec-xwayland";
        off = offPkg "parsec-xwayland";
        desktop = homeOn.xdg.desktopEntries ? parsec-xwayland;
        disabledDesktop = !(homeOff.xdg.desktopEntries ? parsec-xwayland);
        activation = homeOn.home.activation ? parsecConfig;
        permit = homePolicy homeOn "parsec-bin";
        denied = !(homePolicy homeOff "parsec-bin");
      };
      expected = {
        activation = false;
        denied = true;
        desktop = true;
        disabledDesktop = true;
        launcher = true;
        off = true;
        permit = true;
      };
    };
  };
}
