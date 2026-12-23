{
  config,
  lib,
  ...
}: let
  modulesLib = import ../_internal/configurations/lib/modules.nix {inherit lib;};
  registered = lib.unique (
    lib.attrNames (modulesLib.publicModuleAttrs (config.flake.modules.nixos or {}))
    ++ lib.attrNames (modulesLib.publicModuleAttrs (config.flake.modules.homeManager or {}))
  );
  policy = lib.types.submodule {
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
      options = lib.genAttrs registered (_:
        lib.mkOption {
          type = policy;
          default = {};
        });
    };
    description = ''
      Package admissibility policies for registered public features. The native
      module system rejects unknown feature names. Effective features determine
      the package policy applied to the target Nixpkgs configuration.
    '';
  };
}
