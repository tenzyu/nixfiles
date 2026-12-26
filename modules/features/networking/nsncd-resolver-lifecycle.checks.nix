{self, ...}: {
  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: let
    inherit (self.nixosConfigurations) neko5;
    resolver = enabled:
      (neko5.extendModules {
        modules = [{local.features.nsncd-resolver-lifecycle.enable = lib.mkForce enabled;}];
      }).config.environment.etc."resolvconf.conf".text;
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      resolver-lifecycle = pkgs.runCommand "resolver-lifecycle" {} ''
        source ${pkgs.writeText "stock.conf" (resolver false)}
        test -n "$libc_restart"
        test "$libc_restart" != ':'
        source ${pkgs.writeText "selected.conf" (resolver true)}
        test "$libc_restart" = ':'
        test "''${libc:-YES}" != NO
        touch "$out"
      '';
    };
  };
}
