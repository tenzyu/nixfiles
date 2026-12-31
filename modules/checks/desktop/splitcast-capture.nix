{inputs, ...}: {
  perSystem = {
    config,
    lib,
    pkgs,
    system,
    ...
  }: let
    desktopFixture = config.hostFixtures.desktop;
    inherit (desktopFixture) host hm package;
    # The upstream overlay closes over its own callPackage results.
    source = "${inputs.splitcast-zero}/splitcast-zero";
    proxy = pkgs.writeShellScriptBin "zc-obs-proxy" ''
      set -eu
      test "$ZC_AUTO_ARM" = 1
      test -f "$2"
      osu-lazer-capture --stop
      test ! -e "$2"
      touch "$XDG_RUNTIME_DIR/revoked"
    '';
    fixture =
      import "${source}/nix/overlay.nix" (pkgs
        // {
          callPackage = path: args:
            if toString path == "${source}/domains/capture/wayland/proxy.nix"
            then proxy
            else if toString path == "${source}/adapters/obs/plugin.nix"
            then pkgs.emptyDirectory
            else pkgs.callPackage path args;
        })
      pkgs;
    capturePlugin =
      lib.findSingle (p: lib.getName p == "splitcast-zero-obs")
      (throw "Missing Splitcast Zero OBS plugin on ${host.config.networking.hostName}")
      (throw "Duplicate Splitcast Zero OBS plugin on ${host.config.networking.hostName}")
      hm.local.obsStudio.plugins;
  in {
    hostContractsByHost.neko5 = lib.optionalAttrs (system == "x86_64-linux") {
      capture-packages =
        lib.getVersion capturePlugin
        == lib.getVersion (package "osu-lazer-capture")
        && lib.getVersion capturePlugin == lib.getVersion host.pkgs.splitcast-zero-obs-proxy
        && lib.all (p: lib.getName p != "obs-vkcapture") hm.local.obsStudio.plugins;
    };
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      capture-artifacts =
        pkgs.runCommand "capture-artifacts" {
          nativeBuildInputs = [fixture.osu-lazer-capture (pkgs.writeShellScriptBin "osu-lazer" "exit 1") pkgs.python3];
        } ''
          export XDG_RUNTIME_DIR="$TMPDIR" WAYLAND_DISPLAY=fixture
          python3 - <<'PY'
          import configparser
          import os
          from pathlib import Path
          import shlex
          import subprocess

          desktop = configparser.ConfigParser(interpolation=None)
          desktop.read("${fixture.osu-lazer-capture}/share/applications/osu-lazer-capture.desktop")
          entry = desktop["Desktop Entry"]
          assert not entry.getboolean("Terminal")
          command = shlex.split(entry["Exec"])
          assert command[0] == "osu-lazer-capture"
          assert subprocess.run(command, env=dict(os.environ, WAYLAND_DISPLAY="")).returncode != 0
          assert not Path("revoked").exists()
          subprocess.run(command, check=True)
          assert Path("revoked").exists()
          PY
          touch "$out"
        '';
    };
  };
}
