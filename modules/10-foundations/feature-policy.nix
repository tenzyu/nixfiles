{config, lib, ...}: let
  modulesLib = import ../_internal/configurations/lib/modules.nix {inherit lib;};
  registered = lib.unique (
    lib.attrNames (modulesLib.publicModuleAttrs (config.flake.modules.nixos or {}))
    ++ lib.attrNames (modulesLib.publicModuleAttrs (config.flake.modules.homeManager or {}))
  );
  policyType = lib.types.submodule {
    options = {
      unfree = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [];
      };
      permittedInsecure = lib.mkOption {
        type = lib.types.listOf lib.types.str;
        default = [];
      };
    };
  };
in {
  options.flake.local.featurePolicies = lib.mkOption {
    default = {};
    type = lib.types.submodule {
      options = lib.genAttrs registered (name: lib.mkOption {
        type = policyType;
        default = {};
        description = "Package admissibility exceptions for registered feature ${name}.";
      });
    };
  };
}
