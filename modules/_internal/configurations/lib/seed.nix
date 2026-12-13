{
  lib,
  featuresLib,
  composition,
}: let
  dropNullFields = lib.filterAttrs (_: value: value != null);

  compactNixosUsers = lib.mapAttrs (_: user: {
    inherit (user) enable context;
    features = featuresLib.compactFeatureSet user.features;
  });

  # Same projection pipeline for both targets. Only their local schema and
  # additional native defaults differ. Keep native imports/definitions intact.
  projectSeed = {label, projectLocal, nativeDefaults ? (_: [])}:
    (composition.namedPipeline {
      inherit label;
      steps = [
        {
          name = "read-typed-seed";
          run = module: {inherit module; local = module.local or {};};
        }
        {
          name = "project-local";
          run = state: state // {
            projected = projectLocal state.local;
            defaults = nativeDefaults state.local;
          };
        }
        {
          name = "emit-native-module";
          run = state:
            (removeAttrs state.module ["_module" "local"])
            // lib.optionalAttrs (state.module ? local || state.projected != {}) {
              local = state.projected;
            }
            // lib.optionalAttrs (state.defaults != []) {
              imports = (state.module.imports or []) ++ state.defaults;
            };
        }
      ];
    }).run;

  homeIdentityDefaults = local: let
    user = local.user or {};
    fields = dropNullFields {
      username = user.name or null;
      homeDirectory = user.homeDirectory or null;
      stateVersion = user.stateVersion or null;
    };
  in lib.optional (fields != {}) {
    # Native option priority, not a shallow merge of option definitions.
    home = lib.mapAttrs (_: lib.mkDefault) fields;
  };
in {
  inherit dropNullFields compactNixosUsers;

  compactNixosSeedModule = projectSeed {
    label = "nixos-seed-projection";
    projectLocal = local: {
      features = featuresLib.compactFeatureSet (local.features or {});
      users = compactNixosUsers (local.users or {});
    } // lib.optionalAttrs (local ? context) {
      context = dropNullFields local.context;
    };
  };

  compactHomeSeedModule = projectSeed {
    label = "home-manager-seed-projection";
    projectLocal = local: let
      context = dropNullFields (local.context or {});
      user = builtins.intersectAttrs {email = null;} (local.user or {});
    in lib.optionalAttrs (local ? features) {
      features = featuresLib.compactFeatureSet local.features;
    } // lib.optionalAttrs (context != {}) {
      inherit context;
    } // lib.optionalAttrs (user != {}) {
      inherit user;
    };
    nativeDefaults = homeIdentityDefaults;
  };
}
