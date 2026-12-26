{
  lib,
  pkgs,
  ...
}: {
  # The packaged unit uses /usr/bin and the script uses fixed /tmp names.
  systemd.user = {
    services.neko5-module-history = {
      Unit.Description = "Record loaded kernel modules for the next profile review";
      Service = {
        Type = "oneshot";
        PrivateTmp = true;
        UMask = "0077";
        Environment = "PATH=${lib.makeBinPath (with pkgs; [coreutils getent gnugrep gnused gawk])}";
        ExecStart = "${lib.getExe pkgs.modprobed-db} storesilent";
      };
    };
    timers.neko5-module-history = {
      Unit.Description = "Sample module use during desktop sessions";
      Timer = {
        OnStartupSec = "1min";
        OnUnitActiveSec = "15min";
      };
      Install.WantedBy = ["timers.target"];
    };
  };
}
