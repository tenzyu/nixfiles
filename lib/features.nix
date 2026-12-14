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

  # Selection is distinct from an effective feature state. Remove null only at the target boundary.
  selectionOptions = featureNames:
    lib.genAttrs featureNames (featureName: {
      enable = lib.mkOption {
        type = lib.types.nullOr lib.types.bool;
        default = null;
        description = ''
          Selection for ${featureName}.

          null means no explicit selection.
          true/false are emitted into the real module passed to the target module system.
        '';
      };
    });

  # Remove null seed values before handing the module to NixOS/Home Manager.
  # This preserves "unspecified" semantics and avoids seed defaults overriding real module defaults.
  compactFeatureSet = features:
    lib.mapAttrs (_: emit) (lib.filterAttrs (_: specified) features);
}
