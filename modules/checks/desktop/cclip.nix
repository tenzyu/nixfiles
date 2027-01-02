{
  perSystem = {
    config,
    lib,
    pkgs,
    system,
    ...
  }: let
    desktopFixture = config.hostFixtures.desktop;
    inherit (desktopFixture) package hm;
  in {
    checks =
      lib.optionalAttrs (system == "x86_64-linux") {
        cclip-start =
          pkgs.runCommand "cclip-start" {
            nativeBuildInputs = [pkgs.python3];
          } ''
            python3 ${../../features/cclip/_cclip}/test-storage.py ${pkgs.bash}/bin/bash
            touch "$out"
          '';
      }
      // lib.optionalAttrs (system == "x86_64-linux" && hm.local.features.cclip.enable) {
        cclip-data-control =
          pkgs.runCommand "cclip-ext-data-control" {
            nativeBuildInputs = [pkgs.python3];
          } ''
            test -x ${package "cclip-start"}/bin/cclip-start
            python3 ${../../features/cclip/_cclip/test-cclip-data-control.py} \
              ${package "cclip"}/bin \
              ${hm.local.cclip.package.backend}/bin/cclip \
              ${lib.optionalString (hm.local.features.jay.enable && hm.local.features.rofi.enable) "${package "cclip-picker"}/bin/cclip-picker"}
            touch "$out"
          '';
      };
  };
}
