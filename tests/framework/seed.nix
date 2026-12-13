{lib, ...}: let
  composition = import ../../lib/composition.nix {inherit lib;};
  featuresLib = import ../../lib/features.nix {inherit lib;};
  seedLib = import ../../modules/_internal/configurations/lib/seed.nix {inherit lib featuresLib composition;};
in {
  testCompactContextDropsNulls = {
    expr = seedLib.dropNullFields {
      a = "x";
      b = null;
      c = "y";
    };
    expected = {
      a = "x";
      c = "y";
    };
  };

  testCompactNixosSeedModuleOmitsAbsentContext = {
    expr = seedLib.compactNixosSeedModule {
      local.features.alpha.enable = true;
    };
    expected = {
      local.features.alpha.enable = true;
      local.users = {};
    };
  };

  testCompactNixosSeedModuleDropsNullContextFields = {
    expr = seedLib.compactNixosSeedModule {
      local.features.alpha.enable = true;
      local.context = {
        a = "x";
        b = null;
      };
    };
    expected = {
      local.features.alpha.enable = true;
      local.users = {};
      local.context = {
        a = "x";
      };
    };
  };

  testCompactNixosSeedModulePreservesExplicitFalseFeature = {
    expr = seedLib.compactNixosSeedModule {
      local.features = {
        alpha = {enable = true;};
        beta = {enable = false;};
        gamma = {enable = null;};
      };
    };
    expected = {
      local.features = {
        alpha = {enable = true;};
        beta = {enable = false;};
      };
      local.users = {};
    };
  };

  testCompactHomeSeedModuleDropsNixosOnlyUsers = {
    expr = seedLib.compactHomeSeedModule {
      local.users.alice.enable = true;
      local.features.alpha.enable = true;
    };
    expected = {
      local.features.alpha.enable = true;
    };
  };

  testHomeSeedIdentityUsesNativePriority = {
    expr = let
      native = lib.evalModules {
        modules = [
          {
            options = {
              local.user.email = lib.mkOption {type = lib.types.str;};
              local.context.hostName = lib.mkOption {type = lib.types.str;};
              home = lib.genAttrs ["username" "homeDirectory" "stateVersion"]
                (_: lib.mkOption {type = lib.types.str;});
            };
          }
          (seedLib.compactHomeSeedModule {
            local.user = {
              name = "alice";
              email = "alice@x";
              homeDirectory = "/home/alice";
              stateVersion = "26.05";
            };
            local.context.hostName = "neko5";
            home.stateVersion = "26.11";
            imports = [{home.homeDirectory = lib.mkForce "/native/alice";}];
          })
        ];
      };
    in {
      inherit (native.config) home local;
    };
    expected = {
      home = {
        username = "alice";
        homeDirectory = "/native/alice";
        stateVersion = "26.11";
      };
      local.user.email = "alice@x";
      local.context.hostName = "neko5";
    };
  };
}
