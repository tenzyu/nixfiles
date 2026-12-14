{
  lib,
  fpConfig,
}: let
  features = import ../../../lib/features.nix {inherit lib;};
  policies = import ../../../lib/policies.nix {inherit lib features;};
  policyForFeatures = policies.policyForFeatures fpConfig;
  nativePolicy = policy: let
    allowedUnfree = lib.genAttrs policy.unfree (_: true);
  in {
    allowUnfreePredicate = pkg: builtins.hasAttr (lib.getName pkg) allowedUnfree;
    permittedInsecurePackages = policy.permittedInsecure;
  };
in {
  nixosPolicyMaterializerModule = {config, ...}: {
    nixpkgs.config = nativePolicy (policies.mergePolicies (
      [ (policyForFeatures config.local.features) ]
      ++ lib.mapAttrsToList (_: user: policyForFeatures user.local.features) config.home-manager.users
    ));
  };

  homePolicyMaterializerModule = {config, ...}: {
    nixpkgs.config = nativePolicy (policyForFeatures config.local.features);
  };
}
