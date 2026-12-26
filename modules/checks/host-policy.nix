{self, ...}: {
  perSystem = {
    config,
    lib,
    pkgs,
    system,
    ...
  }: let
    hosts = self.nixosConfigurations;
    failures = lib.attrNames (lib.filterAttrs (_: passed: !passed) config.hostContracts);
  in {
    options.hostContracts = lib.mkOption {
      type = lib.types.lazyAttrsOf lib.types.bool;
      default = {};
      description = "Named invariants evaluated together by host-policy.";
    };
    config.hostContracts = lib.optionalAttrs (system == "x86_64-linux") {
      host-evaluation =
        lib.all (host: lib.hasSuffix ".drv" host.config.system.build.toplevel.drvPath)
        (lib.attrValues hosts);
    };
    config.checks = lib.optionalAttrs (system == "x86_64-linux") {
      host-policy = assert lib.assertMsg (failures == []) ("Host contract violations: " + builtins.toJSON failures);
        pkgs.runCommand "host-policy" {} "touch $out";
    };
  };
}
