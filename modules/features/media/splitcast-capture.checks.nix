{self, ...}: {
  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: let
    hosts = self.nixosConfigurations;
    hm = hosts.neko5.config.home-manager.users.tenzyu;
    package = import ../../../tests/desktop/selected-package.nix {
      inherit lib;
      home = hm;
    };
    capturePlugin =
      lib.findFirst (p: lib.getName p == "splitcast-zero-obs")
      (throw "Missing Splitcast Zero OBS plugin on neko5")
      hm.programs.obs-studio.plugins;
  in {
    hostContracts = lib.optionalAttrs (system == "x86_64-linux") {
      capture-packages =
        lib.getVersion capturePlugin
        == lib.getVersion (package "osu-lazer-capture")
        && lib.getVersion capturePlugin == lib.getVersion hosts.neko5.pkgs.splitcast-zero-obs-proxy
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
