{
  perSystem = {
    desktopFixture,
    lib,
    pkgs,
    system,
    ...
  }: let
    inherit (desktopFixture) package;
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      cclip-data-control =
        pkgs.runCommand "cclip-ext-data-control" {
          nativeBuildInputs = [pkgs.python3];
        } ''
          python3 ${./_cclip/test-cclip-data-control.py} ${package "cclip"}/bin
          touch "$out"
        '';
    };
  };
}
