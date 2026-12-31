{
  config,
  lib,
  inputs,
  self,
  ...
}: let
  features = import ../../public/lib/features.nix {inherit lib;};
  users = import ../../public/lib/users.nix {inherit lib features;};
  helpers = {
    inherit (features) featureEnabled;
    inherit (users) userNamesWithFeature mapUsersWithFeature;
    composition = import ../../public/lib/composition.nix {inherit lib;};
  };

  public = lib.filterAttrs (name: _: !(lib.hasPrefix "_" name));
  system = public config.flake.modules.nixos;
  profiles = public config.flake.modules.user;
  schema = import ./_configurations/options.nix {
    inherit lib features;
    nixosFeatureNames = lib.attrNames system;
    userFeatureNames = lib.attrNames profiles;
  };
  policy = import ./_configurations/policies.nix {
    inherit lib features;
    registered = lib.attrNames (system // profiles);
    registry = config.flake.local.featurePolicies;
  };
  managedUsers = import ./_configurations/users.nix {
    inherit features users;
    nixosModules = system;
    profileModules = [schema.userModule] ++ lib.attrValues profiles;
  };
in {
  options.flake.local.featurePolicies = policy.option;
  options.configurations.nixos = lib.mkOption {
    type = lib.types.attrsOf (lib.types.submodule {
      options = {
        system = lib.mkOption {
          type = lib.types.str;
          default = "x86_64-linux";
        };
        homeModules = lib.mkOption {
          type = lib.types.listOf lib.types.deferredModule;
          default = [];
          internal = true;
          description = "Host-scoped modules for enabled managed users.";
        };
        module = lib.mkOption {
          type = lib.types.deferredModuleWith {staticModules = [schema.nixosModule];};
          default = {};
        };
      };
    });
    default = {};
  };

  config.flake.nixosConfigurations =
    lib.mapAttrs (
      name: cfg:
        inputs.nixpkgs.lib.nixosSystem {
          inherit (cfg) system;
          specialArgs = {
            inherit helpers self inputs;
            flakeConfig = config;
          };
          modules =
            [
              inputs.preservation.nixosModules.default
              policy.nixos
              (managedUsers name cfg.homeModules)
              {
                nixpkgs.overlays = config.flake.lib.nixfilesOverlays;
                networking.hostName = lib.mkDefault name;
              }
            ]
            ++ lib.attrValues system
            ++ [cfg.module];
        }
    )
    config.configurations.nixos;
}
