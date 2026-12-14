{lib, ...}: let
  features = import ../../lib/features.nix {inherit lib;};
  policiesLib = import ../../lib/policies.nix {inherit lib features;};
  fpConfig = {
    flake.local.featurePolicies = {
      alpha = {
        unfree = ["alpha-unfree"];
        permittedInsecure = ["alpha-insecure"];
      };
      beta = {
        unfree = ["beta-unfree"];
        permittedInsecure = ["beta-insecure"];
      };
    };
  };
in {
  testPolicyForFeaturesCollectsOnlyEnabled = {
    expr = policiesLib.policyForFeatures fpConfig {
      alpha = {enable = true;};
      beta = {enable = false;};
      gamma = {};
    };
    expected = {
      unfree = ["alpha-unfree"];
      permittedInsecure = ["alpha-insecure"];
    };
  };

  testMergePoliciesEmptyInputNeutral = {
    expr = policiesLib.mergePolicies [];
    expected = {
      unfree = [];
      permittedInsecure = [];
    };
  };

  testMergePoliciesConcatenatesLists = {
    expr = policiesLib.mergePolicies [
      {
        unfree = ["a"];
        permittedInsecure = ["b"];
      }
      {
        unfree = ["c"];
        permittedInsecure = ["d"];
      }
    ];
    expected = {
      unfree = ["a" "c"];
      permittedInsecure = ["b" "d"];
    };
  };

  testMergePoliciesDeduplicates = {
    expr = policiesLib.mergePolicies [
      {
        unfree = ["a" "b"];
        permittedInsecure = [];
      }
      {
        unfree = ["b" "c"];
        permittedInsecure = [];
      }
    ];
    expected = {
      unfree = ["a" "b" "c"];
      permittedInsecure = [];
    };
  };

  testPolicyAggregationDeduplicates = {
    expr = policiesLib.policyForFeatures {
      flake.local.featurePolicies = {
        alpha = {unfree = ["steam"]; permittedInsecure = [];};
        gamma = {unfree = ["steam" "minecraft"]; permittedInsecure = ["legacy"];};
      };
    } {
      gamma.enable = true;
      beta.enable = false;
      alpha.enable = true;
      delta = {};
    };
    expected = {unfree = ["steam" "minecraft"]; permittedInsecure = ["legacy"];};
  };

  testUnknownPolicyRejected = {
    expr = (builtins.tryEval (builtins.deepSeq (policiesLib.policyForFeatures fpConfig {unused.enable = true;}) true)).success;
    expected = false;
  };
}
