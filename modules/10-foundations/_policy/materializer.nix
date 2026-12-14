{
  lib,
  fpConfig,
}: let
  features = import ../../../lib/features.nix {inherit lib;};
  policies = import ../../../lib/policies.nix {inherit lib features;};
  materialize = featureSets: let
    policy = policies.policyForFeatureSets fpConfig.flake.local.featurePolicies featureSets;
  in {
    nixpkgs.config = {
      allowUnfreePredicate = pkg:
        builtins.hasAttr (lib.getName pkg) policy.unfree;
      permittedInsecurePackages = policy.permittedInsecure;
    };
  };
in {
  nixosPolicyMaterializerModule = {config, ...}: {
    config = materialize (
      [config.local.features]
      ++ lib.mapAttrsToList (_: home: home.local.features) config.home-manager.users
    );
  };

  homePolicyMaterializerModule = {config, ...}: {
    config = materialize [config.local.features];
  };
}
