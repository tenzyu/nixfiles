{lib}: let
  features = import ../../modules/_internal/configurations/lib/feature-selection.nix {inherit lib;};
  policiesLib = import ../../modules/_internal/configurations/lib/package-policy.nix {inherit lib features;};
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

  testMergePoliciesPreservesDuplicates = {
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
      unfree = ["a" "b" "b" "c"];
      permittedInsecure = [];
    };
  };

  testPolicyAggregationPreservesOrderingAndExistingDuplicates = {
    expr = policiesLib.policyForFeatures {
      flake.local.featurePolicies = {
        alpha = {unfree = ["steam"];};
        gamma = {unfree = ["steam" "minecraft"]; permittedInsecure = ["legacy"];};
      };
    } {
      gamma.enable = true;
      beta.enable = false;
      alpha.enable = true;
      delta = {};
    };
    expected = {unfree = ["steam" "steam" "minecraft"]; permittedInsecure = ["legacy"];};
  };

  testUnknownPolicyIsNeutral = {
    expr = policiesLib.policyForFeatures fpConfig {unused.enable = true;};
    expected = {unfree = []; permittedInsecure = [];};
  };
}
