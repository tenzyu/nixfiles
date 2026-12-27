{
  lib,
  features,
  registered,
  registry,
}: let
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
  policies = import ../../../lib/policies.nix {inherit lib features;};
  materialize = featureSets: let
    allowed = policies.policyForFeatureSets registry featureSets;
  in {
    nixpkgs.config = {
      allowUnfreePredicate = pkg:
        builtins.hasAttr (lib.getName pkg) allowed.unfree;
      permittedInsecurePackages = allowed.permittedInsecure;
    };
  };
in {
  option = lib.mkOption {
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
  nixos = {config, ...}: {
    config = materialize (
      [config.local.features]
      ++ lib.mapAttrsToList (_: home: home.local.features) config.home-manager.users
    );
  };

  homeManager = {config, ...}: {
    config = materialize [config.local.features];
  };
}
