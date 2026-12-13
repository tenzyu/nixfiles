{lib}: let
  selection = feature: feature.enable or null;
  specified = feature: selection feature != null;
  emit = feature: {inherit (feature) enable;};
in rec {
  featureEnabled = name: features: selection (features.${name} or {}) == true;
  enabledFeatureNames = features:
    lib.attrNames (lib.filterAttrs (name: _: featureEnabled name features) features);

  actualFeatureOptions = featureNames:
    lib.genAttrs featureNames (featureName: {
      enable = lib.mkEnableOption featureName;
    });

  # Seed options are for the flake-parts-side host declaration surface.
  # Use null instead of false so "not specified" does not propagate as an explicit disabled feature.
  seedFeatureOptions = featureNames:
    lib.genAttrs featureNames (featureName: {
      enable = lib.mkOption {
        type = lib.types.nullOr lib.types.bool;
        default = null;
        description = ''
          Seed activation for ${featureName}.

          null means "not specified in this seed module".
          true/false are emitted into the real module passed to the target module system.
        '';
      };
    });

  # A typed host seed is tri-state; the evaluated NixOS user option is bool.
  # Only an explicit seed choice OR a native effective true emits an HM definition.
  # In particular, a native false alone must not suppress HM mkDefault true.
  embeddedHomeFeatures = selectedFeatures: evaluatedFeatures:
    lib.mapAttrs (_: emit) (
      lib.filterAttrs
        (name: feature: specified (selectedFeatures.${name} or {}) || selection feature == true)
        evaluatedFeatures
    );

  # Remove null seed values before handing the module to NixOS/Home Manager.
  # This preserves "unspecified" semantics and avoids seed defaults overriding real module defaults.
  compactFeatureSet = features:
    lib.mapAttrs (_: emit) (lib.filterAttrs (_: specified) features);
}
