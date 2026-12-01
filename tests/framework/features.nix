{lib}: let
  featuresLib = import ../../modules/10-foundations/configuration-adapter/feature-options.lib.nix {inherit lib;};
  evaluateEnable = optionsFor: values:
    (lib.evalModules {
      modules = [
        {options.features = optionsFor ["alpha"];}
        {config.features = values;}
      ];
    }).config.features.alpha.enable;
in {
  testEmbeddedHomeProjectsNativeEnabledFeatures = {
    expr = let
      evaluated = lib.evalModules {
        modules = [
          {options.features = featuresLib.actualFeatureOptions ["alpha" "beta" "gamma"];}
          {config.features = {alpha.enable = true; beta.enable = false;};}
        ];
      };
    in featuresLib.embeddedHomeFeatures {} evaluated.config.features;
    expected = {
      alpha = {enable = true;};
    };
  };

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

  testSeedFeatureOptionsKeys = {
    expr = lib.attrNames (featuresLib.seedFeatureOptions ["alpha" "beta"]);
    expected = ["alpha" "beta"];
  };

  testSeedFeatureOptionsEnableContract = let
    evaluate = evaluateEnable featuresLib.seedFeatureOptions;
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

  testEmbeddedHomePreservesExplicitSelectionsAndNativeTrue = {
    expr = featuresLib.embeddedHomeFeatures {
      alpha.enable = null;
      beta.enable = false;
      gamma.enable = true;
      delta.enable = null;
      epsilon.enable = false;
      zeta.enable = true;
    } {
      alpha.enable = false;
      beta.enable = false;
      gamma.enable = true;
      delta.enable = true;
      epsilon.enable = true;
      zeta.enable = false;
      eta.enable = false;
    };
    expected = {
      beta.enable = false;
      gamma.enable = true;
      delta.enable = true;
      epsilon.enable = true;
      zeta.enable = false;
    };
  };

  testEmbeddedHomeDoesNotForwardImplicitFalse = {
    expr = featuresLib.embeddedHomeFeatures {} {
      implicit.enable = false;
      nativeDefault.enable = true;
    };
    expected = {nativeDefault.enable = true;};
  };
}
