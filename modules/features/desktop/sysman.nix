{self, ...}: {
  flake.modules.homeManager.sysman = {
    config,
    lib,
    pkgs,
    ...
  }: let
    package = pkgs.sysman;
  in {
    config = lib.mkIf config.local.features.sysman.enable {
      home.packages = [package];
      # Only an explicitly started collector; no root helper.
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
    };
  };
  perSystem = {
    lib,
    system,
    ...
  }: let
    primary = self.nixosConfigurations.neko5.config;
    hm = primary.home-manager.users.tenzyu;
  in {
    hostContracts = lib.optionalAttrs (system == "x86_64-linux") {
      sysman-integration =
        (hm.systemd.user.services.sysmand.Install.WantedBy or [])
        == []
        && !(primary.systemd.services ? sysman-helper);
    };
  };
}
