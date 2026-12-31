{lib, ...}: {
  perSystem = {config, ...}: let
    desktopFixture = config.hostFixtures.desktop;
    inherit (desktopFixture) host user;
  in {
    frameworkSuites.native-policy = let
      isInstalled = name: packages: lib.any (pkg: lib.getName pkg == name) packages;
    in {
      # A home-only capability must not create a system feature that can
      # authorize its unfree package independently of the user's selection.
      testHomeOnlyPackageAdmission = {
        expr = let
          disabled =
            (host.extendModules {
              modules = [{local.users.${user}.features.discord.enable = lib.mkForce false;}];
            }).config;
          systemOnly =
            (host.extendModules {
              modules = [
                {
                  local.users.${user}.features.discord.enable = lib.mkForce false;
                  local.features.discord.enable = true;
                }
              ];
            }).config;
          observe = os: {
            enabled = os.local.profiles.${user}.local.features.discord.enable;
            admitted = os.nixpkgs.config.allowUnfreePredicate {pname = "discord";};
            installed = isInstalled "discord" os.local.profiles.${user}.home.packages;
          };
        in {
          registeredSystem = host.options.local.features ? discord;
          enabled = observe host.config;
          disabled = observe disabled;
          systemOnlyAccepted = (builtins.tryEval (builtins.deepSeq systemOnly.local.features true)).success;
        };
        expected = {
          registeredSystem = false;
          enabled = {
            enabled = true;
            admitted = true;
            installed = true;
          };
          disabled = {
            enabled = false;
            admitted = false;
            installed = false;
          };
          systemOnlyAccepted = false;
        };
      };
    };
  };
}
