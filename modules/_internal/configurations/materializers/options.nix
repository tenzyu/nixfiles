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
      type = types.attrsOf (types.submodule {
        options = {
          enable = mkOption {
            type = types.bool;
            default = true;
          };
          accountModule = mkOption {
            type = types.deferredModule;
            default = {};
            description = "Native NixOS user account module for this managed user.";
          };
          homeModule = mkOption {
            type = types.deferredModule;
            default = {};
            description = "Native Home Manager module for this managed user.";
          };
          features = featuresLib.selectionOptions homeFeatureNames;
        };
      });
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

  homeBaseModule = {
    options.local = {
      user = homeUser;
      inherit context;
      features = featuresLib.actualFeatureOptions homeFeatureNames;
    };
    config = {
      programs.home-manager.enable = lib.mkDefault true;
      xdg.enable = lib.mkDefault true;
      home.preferXdgDirectories = lib.mkDefault true;
      home.stateVersion = lib.mkDefault "26.11";
    };
  };

  nixosConfigurationModuleType = seedModuleType (nixosOptions featuresLib.selectionOptions);

  homeConfigurationModuleType = seedModuleType {
    user = homeUser;
    inherit context;
    features = featuresLib.selectionOptions homeFeatureNames;
  };
}
