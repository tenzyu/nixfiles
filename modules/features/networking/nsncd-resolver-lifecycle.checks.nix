{
  perSystem = {
    desktopFixture,
    lib,
    pkgs,
    system,
    ...
  }: let
    inherit (desktopFixture) host;
    resolver = enabled:
      (host.extendModules {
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
