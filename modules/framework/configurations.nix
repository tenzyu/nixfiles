{
  config,
  lib,
  inputs,
  ...
}: let
  features = import ../../lib/features.nix {inherit lib;};
  users = import ../../lib/users.nix {inherit lib features;};
  helpers = {
    inherit (features) featureEnabled enabledFeatureNames;
    inherit (users) usersWithFeature userNamesWithFeature mapUsersWithFeature;
    composition = import ../../lib/composition.nix {inherit lib;};
  };

  # One public module set drives option names, imports and package policy.
  public = lib.filterAttrs (name: _: !(lib.hasPrefix "_" name));
  system = public config.flake.modules.nixos;
  home = public config.flake.modules.homeManager;
  schema = import ./_configurations/options.nix {
    inherit lib features;
    nixosFeatureNames = lib.attrNames system;
    homeFeatureNames = lib.attrNames home;
  };
  policy = import ./_configurations/policies.nix {
    inherit lib features;
    registered = lib.attrNames (system // home);
    registry = config.flake.local.featurePolicies;
  };
  managedUsers = import ./_configurations/users.nix {
    inherit features users;
    nixosModules = system;
    sharedModules = [schema.homeBaseModule] ++ lib.attrValues home;
  };

  nixosOverlays = config.flake.lib.nixfilesOverlays;
  # Keep attrsOf/submodule so editor tooling can descend into concrete host and user options.
  configurationOptions = moduleType:
    lib.mkOption {
      type = lib.types.attrsOf (lib.types.submodule {
        options = {
          system = lib.mkOption {
            type = lib.types.str;
            default = "x86_64-linux";
          };
          module = lib.mkOption {
            type = moduleType;
            default = {};
          };
        };
      });
      default = {};
    };
in {
  config.flake.lib.helpers = helpers;
  options.flake.local.featurePolicies = policy.option;
  options.configurations = {
    nixos = configurationOptions schema.nixosConfigurationModuleType;
    homeManager = configurationOptions schema.homeConfigurationModuleType;
  };

  config.flake.nixosConfigurations =
    lib.mapAttrs
    (
      name: cfg:
        inputs.nixpkgs.lib.nixosSystem {
          system = cfg.system;

          specialArgs = {
            inherit helpers;
          };

          modules =
            [
              inputs.home-manager.nixosModules.home-manager
              inputs.preservation.nixosModules.default
              policy.nixos
              (managedUsers name)
              {
                nixpkgs.overlays = nixosOverlays;
                networking.hostName = lib.mkDefault name;
              }
            ]
            ++ lib.attrValues system
            ++ [
              cfg.module
            ];
        }
    )
    config.configurations.nixos;

  config.flake.homeConfigurations =
    lib.mapAttrs
    (
      name: cfg: let
        basePkgs = inputs.nixpkgs.legacyPackages.${cfg.system};
        overlayedPkgs = basePkgs.appendOverlays nixosOverlays;
      in
        inputs.home-manager.lib.homeManagerConfiguration {
          pkgs = overlayedPkgs;

          extraSpecialArgs = {
            inherit helpers;
            configurationName = name;
            # Home Manager's embedded integration supplies osConfig itself.
            # For the standalone route, supply the absent OS explicitly:
            # lib.evalModules does not honor optional function-argument defaults.
            osConfig = null;
          };

          modules =
            [
              schema.homeDefaultsModule
              policy.homeManager
            ]
            ++ lib.attrValues home
            ++ [
              cfg.module
            ];
        }
    )
    config.configurations.homeManager;
}
