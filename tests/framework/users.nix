{lib, ...}: let
  featuresLib = import ../../lib/features.nix {inherit lib;};
  usersLib = import ../../lib/users.nix {
    inherit lib;
    features = featuresLib;
  };
  projection = import ../../modules/framework/_configurations/users.nix {
    inherit lib usersLib;
    nixosModules = {fixture-game = {};};
  };
  projectionConfig = disabled:
    (lib.evalModules {
      modules = [
        ({lib, ...}: {
          options.local.users = lib.mkOption {
            type = lib.types.attrsOf lib.types.anything;
            default = {};
          };
          options.local.features.fixture-game.enable = lib.mkOption {
            type = lib.types.bool;
            default = false;
          };
          options.assertions = lib.mkOption {
            type = lib.types.listOf lib.types.anything;
            default = [];
          };
          config = lib.mkMerge [
            {
              local.users.alice = {
                enable = true;
                features.fixture-game.enable = true;
              };
            }
            (lib.mkIf disabled {
              local.features.fixture-game.enable = false;
            })
          ];
        })
        projection.userSeededNixosFeaturesModule
      ];
    }).config;
in {
  testEnabledUsersExcludesExplicitFalse = {
    expr = usersLib.enabledUsers {
      alice = {enable = false;};
      bob = {enable = true;};
    };
    expected = {
      bob = {enable = true;};
    };
  };

  testEnabledUsersIncludesImplicitEnabled = {
    expr = usersLib.enabledUsers {
      alice = {};
      carol = {enable = true;};
    };
    expected = {
      alice = {};
      carol = {enable = true;};
    };
  };

  testProjectionRespectsExplicitSystemDisable = let
    evaluate = disabled: let
      cfg = projectionConfig disabled;
    in {
      enabled = cfg.local.features.fixture-game.enable;
      admitted = (builtins.tryEval (lib.asserts.checkAssertWarn cfg.assertions [] true)).success;
    };
  in {
    expr = {
      automatic = evaluate false;
      blocked = evaluate true;
    };
    expected = {
      automatic = {
        enabled = true;
        admitted = true;
      };
      blocked = {
        enabled = false;
        admitted = false;
      };
    };
  };
}
