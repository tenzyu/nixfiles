{lib, ...}: let
  features = import ../../../public/lib/features.nix {inherit lib;};
  policies = import ../../../public/lib/policies.nix {inherit lib features;};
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

  testPolicyAdmission = {
    expr = {
      accepted = (resolve [{alpha.enable = true;}]).permittedInsecure;
      neutral = resolve [{} {alpha.enable = false;}];
      unknown = (builtins.tryEval (builtins.deepSeq (resolve [{typo.enable = true;}]) true)).success;
    };
    expected = {
      accepted = ["legacy"];
      neutral = {
        unfree = {};
        permittedInsecure = [];
      };
      unknown = false;
    };
  };
}
