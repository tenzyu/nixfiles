{lib, ...}: let
  features = import ../../lib/features.nix {inherit lib;};
  policies = import ../../lib/policies.nix {inherit lib features;};
  registry = {
    alpha = {
      unfree = ["a" "shared"];
      permittedInsecure = ["legacy"];
    };
    beta = {
      unfree = ["b" "shared"];
      permittedInsecure = ["legacy" "older"];
    };
    gamma = {
      unfree = [];
      permittedInsecure = [];
    };
  };
  resolve = policies.policyForFeatureSets registry;
in {
  testOnlyEffectiveFeaturesContribute = {
    expr = resolve [
      {
        alpha.enable = true;
        beta.enable = false;
        gamma.enable = true;
      }
    ];
    expected = {
      unfree = {
        a = true;
        shared = true;
      };
      permittedInsecure = ["legacy"];
    };
  };

  testMultipleScopesUnionExceptions = {
    expr = resolve [
      {
        alpha.enable = true;
        beta.enable = false;
      }
      {
        alpha.enable = true;
        beta.enable = true;
      }
    ];
    expected = {
      unfree = {
        a = true;
        b = true;
        shared = true;
      };
      permittedInsecure = ["legacy" "older"];
    };
  };

  testEmptyScopeIsNeutral = {
    expr = resolve [{} {alpha.enable = false;}];
    expected = {
      unfree = {};
      permittedInsecure = [];
    };
  };

  testUnknownEnabledFeatureRejected = {
    expr = (builtins.tryEval (builtins.deepSeq (resolve [{typo.enable = true;}]) true)).success;
    expected = false;
  };
}
