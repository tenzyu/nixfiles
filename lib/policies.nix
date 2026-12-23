{
  lib,
  features,
}: {
  # A package exception is a set member, not one entry per requesting scope.
  policyForFeatureSets = registry: featureSets: let
    enabled = lib.unique (lib.concatMap features.enabledFeatureNames featureSets);
    active = map (name: registry.${name} or (throw "Package policy requested for unregistered feature: ${name}")) enabled;
  in {
    unfree = lib.genAttrs (lib.concatMap (policy: policy.unfree) active) (_: true);
    permittedInsecure = lib.unique (lib.concatMap (policy: policy.permittedInsecure) active);
  };
}
