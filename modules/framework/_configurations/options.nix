{
  lib,
  nixosFeatureNames,
  userFeatureNames,
  features,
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

  homeUser = {
    email = mkOption {
      type = types.str;
      default = "";
    };
  };

  nixosOptions = {
    inherit context;
    features = features.actualFeatureOptions nixosFeatureNames;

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
            description = "Native user profile module for this managed user.";
          };
          features = features.selectionOptions userFeatureNames;
        };
      });
    };
  };
in {
  nixosModule = {
    _file = toString ./options.nix;
    options.local = nixosOptions;
  };
  userModule = {
    _file = toString ./options.nix;
    imports = [./profile.nix ./files.nix ./xdg.nix];
    options.local = {
      user = homeUser;
      inherit context;
      features = features.actualFeatureOptions userFeatureNames;
    };
  };
}
