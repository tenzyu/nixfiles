{config, lib, ...}: let
  features = import ./feature-selection.lib.nix {inherit lib;};
  users = import ./user-selection.lib.nix {inherit lib features;};
  policies = import ./package-policy.lib.nix {inherit lib features;};
  policyForFeatures = policies.policyForFeatures config;
  nixpkgsPolicyModule = {
    config,
    lib,
    ...
  }: let
    # One shared thunk for all package checks: build a name-indexed set
    # instead of repeatedly deduplicating and scanning an allowlist.
    allowedUnfree = lib.genAttrs config.local.nixpkgsPolicy.unfree (_: true);
  in {
    options.local.nixpkgsPolicy = lib.mkOption {
      type = lib.types.submodule {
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
      default = {};
    };

    config.nixpkgs.config = lib.mkIf (!(config.local.context.embeddedInNixOS or false)) {
      allowUnfreePredicate = pkg:
        builtins.hasAttr (lib.getName pkg) allowedUnfree;

      permittedInsecurePackages =
        lib.unique config.local.nixpkgsPolicy.permittedInsecure;
    };
  };

  nixosPolicyMaterializerModule = {
    config,
    lib,
    ...
  }: let
    systemPolicy = policyForFeatures config.local.features;

    userPolicies =
      lib.mapAttrsToList
      (_userName: user: policyForFeatures user.features)
      (users.enabledUsers config.local.users);

    policy = policies.mergePolicies ([systemPolicy] ++ userPolicies);
  in {
    config = {
      local.nixpkgsPolicy.unfree = lib.mkAfter policy.unfree;
      local.nixpkgsPolicy.permittedInsecure = lib.mkAfter policy.permittedInsecure;
    };
  };

  homePolicyMaterializerModule = {
    config,
    lib,
    ...
  }: let
    policy = policyForFeatures config.local.features;
  in {
    config = lib.mkIf (!config.local.context.embeddedInNixOS) {
      local.nixpkgsPolicy.unfree = lib.mkAfter policy.unfree;
      local.nixpkgsPolicy.permittedInsecure = lib.mkAfter policy.permittedInsecure;
    };
  };
in {
  # WHY: NixOS owns the shared package set. Standalone Home Manager evaluates
  # its own policy; embedded Home Manager must not configure nixpkgs again.
  config.flake.modules.nixos._package-policy.imports = [
    nixpkgsPolicyModule
    nixosPolicyMaterializerModule
  ];
  config.flake.modules.homeManager._package-policy.imports = [
    nixpkgsPolicyModule
    homePolicyMaterializerModule
  ];
  options.flake.local.featurePolicies = lib.mkOption {
    default = {};
    type = lib.types.attrsOf (lib.types.submodule {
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
    });
    description = ''
      Per-feature package admissibility policy declarations. Each feature
      module may declare its required unfree and permittedInsecure package
      names here; the native package policy module collects the active feature
      set's policy into `local.nixpkgsPolicy`.
    '';
  };
}
