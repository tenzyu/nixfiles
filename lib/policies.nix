{
  lib,
  features,
}: rec {
  mergePolicies = policies: {
    unfree = lib.unique (lib.concatMap (policy: policy.unfree) policies);
    permittedInsecure = lib.unique (lib.concatMap (policy: policy.permittedInsecure) policies);
  };

  policyForFeatures = flakeConfig: effectiveFeatures:
    mergePolicies (
      map
      (name: flakeConfig.flake.local.featurePolicies.${name} or (throw "Package policy requested for unregistered feature: ${name}"))
      (features.enabledFeatureNames effectiveFeatures)
    );
}
