{
  lib,
  nixosFeatureNames,
  homeFeatureNames,
  featuresLib,
}: let
  inherit (lib) mkOption types;

  nullable = type:
    mkOption {
      type = types.nullOr type;
      default = null;
    };

  context = {
    flakePath = nullable types.str;
  };

  # Only metadata that Home Manager has no native option for.
  homeUser = {
    email = mkOption {
      type = types.str;
      default = "";
    };
  };

  nixosOptions = featureOptions: {
    inherit context;
    features = featureOptions nixosFeatureNames;

    users = mkOption {
      default = {};
      type = types.attrsOf (types.submodule ({name, ...}: {
        options = {
          enable = mkOption {
            type = types.bool;
            default = true;
          };
          context = {
            isAdmin = mkOption {
              type = types.bool;
              default = false;
            };
            email = mkOption {
              type = types.str;
              default = "";
            };
            homeDirectory = mkOption {
              type = types.str;
              default = "/home/${name}";
            };
            homeStateVersion = mkOption {
              type = types.str;
              default = "26.11";
            };
          };
          features = featuresLib.selectionOptions homeFeatureNames;
        };
      }));
    };
  };

  # Keep local.* visible in debug.options for nixd and accept direct target options.
  seedModuleType = localOptions:
    types.submodule {
      freeformType = types.attrsOf types.anything;
      options.local = localOptions;
    };
in {
  nixosOptionsModule = {
    _file = toString ./options.nix;
    options.local = nixosOptions featuresLib.actualFeatureOptions;
  };

  homeFeatureOptionsModule.options.local = {
    user = homeUser;
    inherit context;
    features = featuresLib.actualFeatureOptions homeFeatureNames;
  };

  nixosConfigurationModuleType = seedModuleType (nixosOptions featuresLib.selectionOptions);

  homeConfigurationModuleType = seedModuleType {
    user = homeUser;
    inherit context;
    features = featuresLib.selectionOptions homeFeatureNames;
  };
}
