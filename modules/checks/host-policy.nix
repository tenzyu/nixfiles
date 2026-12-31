{self, ...}: {
  perSystem = {
    config,
    lib,
    pkgs,
    system,
    ...
  }: let
    contracts = lib.types.lazyAttrsOf lib.types.bool;
    policy = assertions: let
      failures = lib.attrNames (lib.filterAttrs (_: passed: !passed) assertions);
    in
      assert lib.assertMsg (failures == []) ("Host contract violations: " + builtins.toJSON failures);
        pkgs.runCommand "host-policy" {} "touch $out";
  in {
    options = {
      hostContracts = lib.mkOption {
        type = contracts;
        default = {};
        description = "Fleet-wide invariants evaluated by host-policy.";
      };
      hostContractsByHost = lib.mkOption {
        type = lib.types.lazyAttrsOf contracts;
        default = {};
        description = "Assertions enforced on one machine and in fleet validation.";
      };
      hostPolicies = lib.mkOption {
        type = lib.types.lazyAttrsOf lib.types.package;
        internal = true;
        readOnly = true;
      };
    };
    config = lib.mkIf (system == "x86_64-linux") {
      hostContractsByHost =
        lib.mapAttrs (_: host: {
          host-evaluation = lib.hasSuffix ".drv" host.config.system.build.toplevel.drvPath;
        })
        self.nixosConfigurations;
      hostPolicies = lib.mapAttrs (_: policy) config.hostContractsByHost;
      checks.host-policy = policy (config.hostContracts
        // lib.concatMapAttrs (host:
          lib.mapAttrs' (name: lib.nameValuePair "${host}.${name}"))
        config.hostContractsByHost);
    };
  };
}
