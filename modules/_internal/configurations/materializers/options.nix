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

  nixosOptions = {
    inherit context;
    features = featuresLib.actualFeatureOptions nixosFeatureNames;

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

  nixosOptionsModule = {
    _file = toString ./options.nix;
    options.local = nixosOptions;
  };
  homeOptionsModule = {
    _file = toString ./options.nix;
    options.local = {
      user = homeUser;
      inherit context;
      features = featuresLib.actualFeatureOptions homeFeatureNames;
    };
  };
  homeDefaultsModule = {
    programs.home-manager.enable = lib.mkDefault true;
    xdg.enable = lib.mkDefault true;
    home.preferXdgDirectories = lib.mkDefault true;
    home.stateVersion = lib.mkDefault "26.11";
  };
in {
  # Static modules are both the introspection schema and the native option
  # declarations. Deferred modules are imported once in the target fixpoint.
  inherit homeDefaultsModule;
  homeBaseModule.imports = [homeOptionsModule homeDefaultsModule];
  nixosConfigurationModuleType = types.deferredModuleWith {
    staticModules = [nixosOptionsModule];
  };
  homeConfigurationModuleType = types.deferredModuleWith {
    staticModules = [homeOptionsModule];
  };
}
