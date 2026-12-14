{lib, ...}: let
  featuresLib = import ../../lib/features.nix {inherit lib;};
  seedLib = import ../../modules/_internal/configurations/lib/seed.nix {inherit lib featuresLib;};
in {
  testCompactContextDropsNulls = {
    expr = seedLib.dropNullFields {a = "x"; b = null; c = "y";};
    expected = {a = "x"; c = "y";};
  };

  testCompactNixosSeedModulePreservesExplicitFalseFeature = {
    expr = seedLib.compactNixosSeedModule {
      local.features = {
        alpha.enable = true;
        beta.enable = false;
        gamma.enable = null;
      };
      system.stateVersion = "24.05";
    };
    expected = {
      local.features = {alpha.enable = true; beta.enable = false;};
      system.stateVersion = "24.05";
    };
  };

  testProjectionPreservesNewTypedFields = {
    expr = seedLib.compactNixosSeedModule {
      local = {
        futureMetadata = "retained";
        context = {flakePath = null; futureField = "retained";};
        users.alice = {
          enable = true;
          futureMetadata = "retained";
          features.alpha.enable = null;
        };
      };
    };
    expected.local = {
      futureMetadata = "retained";
      context.futureField = "retained";
      users.alice = {
        enable = true;
        futureMetadata = "retained";
        features = {};
      };
    };
  };

  testProjectionPreservesNativeDefinitionsAndImports = {
    expr = let
      native = lib.evalModules {
        modules = [
          {options.homeDirectory = lib.mkOption {type = lib.types.str;};}
          (seedLib.compactHomeSeedModule {
            homeDirectory = lib.mkDefault "/seed";
            imports = [{homeDirectory = lib.mkForce "/native/alice";}];
          })
        ];
      };
    in native.config.homeDirectory;
    expected = "/native/alice";
  };

  testUnknownLocalFieldReachesNativeRejection = {
    expr = let
      target = lib.evalModules {
        modules = [
          {options.local.user.email = lib.mkOption {type = lib.types.str; default = "";};}
          (seedLib.compactHomeSeedModule {local.user.unknown = "not silently dropped";})
        ];
      };
    in (builtins.tryEval (builtins.deepSeq target.config.local true)).success;
    expected = false;
  };
}
