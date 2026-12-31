{lib, ...}: let
  featuresLib = import ../../../public/lib/features.nix {inherit lib;};
  evaluateEnable = optionsFor: values:
    (lib.evalModules {
      modules = [
        {options.features = optionsFor ["alpha"];}
        {config.features = values;}
      ];
    }).config.features.alpha.enable;
in {
  testCompactFeatureSetDropsNullAndMissing = {
    expr = featuresLib.compactFeatureSet {
      alpha = {enable = true;};
      beta = {enable = false;};
      gamma = {enable = null;};
      delta = {};
    };
    expected = {
      alpha = {enable = true;};
      beta = {enable = false;};
    };
  };

  testActualFeatureOptionsKeys = {
    expr = lib.attrNames (featuresLib.actualFeatureOptions ["alpha" "beta"]);
    expected = ["alpha" "beta"];
  };

  testActualFeatureOptionsEnableContract = let
    evaluate = evaluateEnable featuresLib.actualFeatureOptions;
  in {
    expr = {
      absent = evaluate {};
      enabled = evaluate {alpha.enable = true;};
      disabled = evaluate {alpha.enable = false;};
      rejectsNull = !(builtins.tryEval (evaluate {alpha.enable = null;})).success;
      rejectsString = !(builtins.tryEval (evaluate {alpha.enable = "true";})).success;
    };
    expected = {
      absent = false;
      enabled = true;
      disabled = false;
      rejectsNull = true;
      rejectsString = true;
    };
  };

  testSelectionOptionsKeys = {
    expr = lib.attrNames (featuresLib.selectionOptions ["alpha" "beta"]);
    expected = ["alpha" "beta"];
  };

  testSelectionOptionsEnableContract = let
    evaluate = evaluateEnable featuresLib.selectionOptions;
  in {
    expr = {
      absent = evaluate {};
      unspecified = evaluate {alpha.enable = null;};
      enabled = evaluate {alpha.enable = true;};
      disabled = evaluate {alpha.enable = false;};
      rejectsString = !(builtins.tryEval (evaluate {alpha.enable = "true";})).success;
    };
    expected = {
      absent = null;
      unspecified = null;
      enabled = true;
      disabled = false;
      rejectsString = true;
    };
  };

  testMergedSelectionProjectsOnlyExplicitValues = {
    expr = let
      merged =
        (lib.evalModules {
          modules = [
            {options.features = featuresLib.selectionOptions ["alpha" "beta" "gamma" "delta"];}
            {
              features.alpha.enable = true;
              features.beta.enable = false;
            }
            {
              features.alpha.enable = lib.mkForce null;
              features.gamma.enable = lib.mkDefault true;
            }
          ];
        }).config.features;
    in
      featuresLib.compactFeatureSet merged;
    expected = {
      beta.enable = false;
      gamma.enable = true;
    };
  };
}
