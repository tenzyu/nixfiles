{lib}: let
  selection = feature: feature.enable or null;
  specified = feature: selection feature != null;
  emit = feature: {inherit (feature) enable;};
in rec {
  featureEnabled = name: features: selection (features.${name} or {}) == true;
  subfeatureEnabled = name: path: config: let
    section = config.local.${name} or {};
    target = lib.attrByPath (lib.toList path) {} section;
  in
    featureEnabled name (config.local.features or {})
    && (section.enable or false)
    && (target.enable or (section.autoEnable or true));
  enabledFeatureNames = features:
    lib.attrNames (lib.filterAttrs (name: _: featureEnabled name features) features);

  actualFeatureOptions = featureNames:
    lib.genAttrs featureNames (featureName: {
      enable = lib.mkEnableOption featureName;
    });

  # A selection is not an effective boolean: null delegates to the target.
  selectionOptions = featureNames:
    lib.genAttrs featureNames (featureName: {
      enable = lib.mkOption {
        type = lib.types.nullOr lib.types.bool;
        default = null;
        description = ''
          Selection of ${featureName}.

          null means "no selection at this boundary".
          true/false become definitions in the target module system.
        '';
      };
    });

  # Remove unspecified selections before handing the module to the target module system.
  # This preserves "unspecified" semantics and avoids seed defaults overriding real module defaults.
  compactFeatureSet = features:
    lib.mapAttrs (_: emit) (lib.filterAttrs (_: specified) features);
}
