{
  perSystem = {
    desktopFixture,
    lib,
    pkgs,
    system,
    ...
  }: let
    inherit (desktopFixture) host hm package;
    capturePlugin =
      lib.findSingle (p: lib.getName p == "splitcast-zero-obs")
      (throw "Missing Splitcast Zero OBS plugin on ${host.config.networking.hostName}")
      (throw "Duplicate Splitcast Zero OBS plugin on ${host.config.networking.hostName}")
      hm.programs.obs-studio.plugins;
  in {
    hostContracts = lib.optionalAttrs (system == "x86_64-linux") {
      capture-packages =
        lib.getVersion capturePlugin
        == lib.getVersion (package "osu-lazer-capture")
        && lib.getVersion capturePlugin == lib.getVersion host.pkgs.splitcast-zero-obs-proxy
        && lib.all (p: lib.getName p != "obs-vkcapture") hm.programs.obs-studio.plugins;
    };
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      capture-artifacts = pkgs.runCommand "capture-artifacts" {} ''
        test -f ${capturePlugin}/lib/obs-plugins/splitcast-zero-obs.so
        test -x ${package "osu-lazer-capture"}/bin/osu-lazer-capture
        desktopEntry=${package "osu-lazer-capture"}/share/applications/osu-lazer-capture.desktop
        grep -Fx 'Exec=osu-lazer-capture' "$desktopEntry"
        grep -Fx 'Terminal=false' "$desktopEntry"
        touch "$out"
      '';
    };
  };
}
