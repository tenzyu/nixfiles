{
  lib,
  self,
  ...
}: {
  perSystem = {leafFixture, ...}: {
    frameworkSuites.native-policy = let
      neko5 = self.nixosConfigurations.neko5;
      isInstalled = name: packages: lib.any (pkg: lib.getName pkg == name) packages;
    in {
      # A home-only capability must not create a system feature that can
      # authorize its unfree package independently of the user's selection.
      testHomeOnlyPackageAdmission = {
        expr = let
          disabled =
            (neko5.extendModules {
              modules = [{local.users.tenzyu.features.discord.enable = lib.mkForce false;}];
            }).config;
          systemOnly =
            (neko5.extendModules {
              modules = [
                {
                  local.users.tenzyu.features.discord.enable = lib.mkForce false;
                  local.features.discord.enable = true;
                }
              ];
            }).config;
          observe = host: {
            enabled = host.home-manager.users.tenzyu.local.features.discord.enable;
            admitted = host.nixpkgs.config.allowUnfreePredicate {pname = "discord";};
            installed = isInstalled "discord" host.home-manager.users.tenzyu.home.packages;
          };
        in {
          registeredSystem = neko5.options.local.features ? discord;
          enabled = observe neko5.config;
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
    frameworkSuites.leaf.discord = let
      inherit (leafFixture) hm has homeOff homePolicy offPkg;
      homeOn = hm ["discord"] {};
      onPkg = name: has name homeOn.home.packages;
    in {
      expr = {
        on = onPkg "discord";
        off = offPkg "discord";
        permit = homePolicy homeOn "discord";
        denied = !(homePolicy homeOff "discord");
        unrelated = !(homePolicy homeOn "unrelated-proprietary");
      };
      expected = {
        denied = true;
        off = true;
        on = true;
        permit = true;
        unrelated = true;
      };
    };
  };
}
