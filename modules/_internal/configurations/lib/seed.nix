{lib, featuresLib}: let
  dropNullFields = lib.filterAttrs (_: value: value != null);
  # The typed seed is ordinary configuration data, not unevaluated module
  # definitions. Preserve all fields; only selection omission is translated.
  compactLocal = local:
    local
    // lib.optionalAttrs (local ? features) {
      features = featuresLib.compactFeatureSet local.features;
    }
    // lib.optionalAttrs (local ? context) {
      context = dropNullFields local.context;
    };
  compactNixosUsers = lib.mapAttrs (_: compactLocal);
  projectSeed = projectLocal: module:
    (removeAttrs module ["_module" "local"])
    // lib.optionalAttrs (module ? local) {
      local = projectLocal module.local;
    };
in {
  inherit dropNullFields compactNixosUsers;

  compactNixosSeedModule = projectSeed (local:
    compactLocal local
    // lib.optionalAttrs (local ? users) {
      users = compactNixosUsers local.users;
    });

  compactHomeSeedModule = projectSeed compactLocal;
}
