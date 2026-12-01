{
  config,
  lib,
  inputs,
  ...
}: let
  fpConfig = config;

  modulesLib = import ./module-registry.lib.nix {inherit lib;};
  featuresLib = import ./feature-options.lib.nix {inherit lib;};
  usersLib = import ./user-projection.lib.nix {inherit lib featuresLib;};
  inherit (fpConfig.flake.lib.helpers) composition;
  seedLib = import ./seed-projection.lib.nix {inherit lib featuresLib usersLib composition;};

  registeredNixos = fpConfig.flake.modules.nixos;
  registeredHome = fpConfig.flake.modules.homeManager;
  nixosModules = modulesLib.publicModuleAttrs registeredNixos;
  homeModules = modulesLib.publicModuleAttrs registeredHome;

  nixosFeatureNames = lib.attrNames nixosModules;
  homeFeatureNames = lib.attrNames homeModules;

  helpers = fpConfig.flake.lib.helpers;

  # WHY: Reserved nonselectable module entries must still participate in
  # native evaluation; otherwise removing a feature could bypass admission.
  nixosModuleList = lib.mapAttrsToList (modulesLib.tagModule "nixos") registeredNixos;
  homeModuleList = lib.mapAttrsToList (modulesLib.tagModule "homeManager") registeredHome;

  optionsMaterializers = import ./options.lib.nix {
    inherit lib nixosFeatureNames homeFeatureNames featuresLib composition;
  };


  userMaterializers = import ./accounts.lib.nix {
    inherit lib nixosModules usersLib;
  };

  embeddedHome = import ./embedded-home.lib.nix {
    inherit homeModuleList;
    inherit (optionsMaterializers) homeFeatureOptionsModule;

    inherit (featuresLib) embeddedHomeFeatures;
    inherit (usersLib) enabledUsers;
  };

  nixosOverlays = fpConfig.flake.lib.nixfilesOverlays;
  # WHY: deferredModule does not expose the concrete seed options to nixd.
  # Typed submodules preserve editor completion without replacing native merge.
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
  imports = [inputs.flake-parts.flakeModules.modules];

  options.flake.lib = lib.mkOption {
    type = lib.types.lazyAttrsOf lib.types.raw;
    default = {};
    description = "Shared helpers and overlays.";
  };
  # WHY: nixd needs the typed flake-parts seed option tree.
  config.debug = true;
  config.flake.modules = {nixos = {}; homeManager = {};};

  options.configurations = {
    nixos = configurationOptions optionsMaterializers.nixosConfigurationModuleType;
    homeManager = configurationOptions optionsMaterializers.homeConfigurationModuleType;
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
              optionsMaterializers.nixosOptionsModule
              userMaterializers.userSeededNixosFeaturesModule
              userMaterializers.nixosUserAccountsModule
              {
                nixpkgs.overlays = nixosOverlays;
              }
              (embeddedHome (cfg.module.local.users or {}))
              {
                networking.hostName = lib.mkDefault name;
              }
              {
                local.context = {
                  hostName = lib.mkDefault name;
                  nixosConfigurationName = lib.mkDefault name;
                };
              }
            ]
            ++ nixosModuleList
            ++ [
              (seedLib.compactNixosSeedModule cfg.module)
            ];
        }
    )
    fpConfig.configurations.nixos;

  config.flake.homeConfigurations =
    lib.mapAttrs
    (
      _name: cfg: let
        basePkgs = inputs.nixpkgs.legacyPackages.${cfg.system};
        overlayedPkgs = basePkgs.appendOverlays nixosOverlays;
      in
        inputs.home-manager.lib.homeManagerConfiguration {
          pkgs = overlayedPkgs;

          extraSpecialArgs = {
            inherit helpers;
          };

          modules =
            [
              optionsMaterializers.homeFeatureOptionsModule
            ]
            ++ homeModuleList
            ++ [
              (seedLib.compactHomeSeedModule cfg.module)
            ];
        }
    )
    fpConfig.configurations.homeManager;
}
