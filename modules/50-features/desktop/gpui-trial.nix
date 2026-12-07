{lib, ...}: {
  flake.modules.homeManager = lib.genAttrs [
    "skwir"
    "zex"
    "tty7"
    "quiet-md"
    "aviary"
    "sysman"
  ] (name: {config, lib, pkgs, ...}: let
    package = (import ../../../assets/packages/gpui-trial.nix {pkgs = pkgs.unstable;}).${name};
  in {
    config = lib.mkIf config.local.features.${name}.enable (lib.mkMerge [
      {home.packages = [package];}
      (lib.optionalAttrs (name == "sysman") {
        # No WantedBy: only start when an operator explicitly requests it.
        # No root helper, privileged Wayland socket or global trust changes.
        systemd.user.services.sysmand = {
          Unit = {
            Description = "Sysman trial metrics collector";
            PartOf = ["graphical-session.target"];
          };
          Service = {
            ExecStart = "${package}/bin/sysmand";
            Restart = "on-failure";
            RestartSec = 10;
            Nice = 10;
            UMask = "0077";
          };
        };
        xdg.configFile."sysman/config.toml".text = ''
          [general]
          interval = 5
          fsync = false

          [modules.processes]
          interval = 15

          [modules.cgroups]
          interval = 15

          [modules.hwmon]
          interval = 30
        '';
      })
    ]);
  });
}
