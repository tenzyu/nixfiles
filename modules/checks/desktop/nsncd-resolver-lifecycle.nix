{
  perSystem = {
    config,
    lib,
    pkgs,
    system,
    ...
  }: let
    desktopFixture = config.hostFixtures.desktop;
    inherit (desktopFixture) host;
    resolver = enabled: let
      selected = host.config.local.features.nsncd-resolver-lifecycle.enable;
      candidate =
        if selected == enabled
        then host
        else
          host.extendModules {
            modules = [{local.features.nsncd-resolver-lifecycle.enable = lib.mkForce enabled;}];
          };
    in
      candidate.config.environment.etc."resolvconf.conf".text;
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
