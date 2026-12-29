{
  pkgs,
  spec,
  dirs,
  description,
  envFile,
  serverBinary,
}: let
  account = {
    User = spec.user;
    Group = spec.user;
    WorkingDirectory = dirs.home;
  };
  network = ["network-online.target" "tailscaled.service"];
in {
  prepare = ''
    set -euo pipefail

    mkdir -p ${dirs.serverDir} ${dirs.backupsDir}
    chmod 0750 ${dirs.home} ${dirs.gameDir} ${dirs.serverDir} ${dirs.backupsDir}
  '';

  server = {
    inherit description;
    wantedBy = ["multi-user.target"];
    wants = network;
    after = network;
    # Keep running games up across system rebuilds.
    restartIfChanged = false;
    unitConfig.ConditionPathExists = [envFile serverBinary];
    path = with pkgs; [coreutils steam-run];
    environment.HOME = dirs.home;
    serviceConfig =
      account
      // {
        EnvironmentFile = envFile;
        Restart = "on-failure";
        RestartSec = "10s";
        TimeoutStartSec = "5min";
        TimeoutStopSec = "120s";
        KillSignal = "SIGINT";
        LimitNOFILE = 1048576;
      };
  };

  update = {
    description = "Install or update ${description}";
    wants = ["network-online.target"];
    after = ["network-online.target"];
    path = with pkgs; [coreutils findutils gnutar gzip steamcmd];
    environment.HOME = dirs.home;
    serviceConfig =
      account
      // {
        Type = "oneshot";
        TimeoutStartSec = "45min";
      };
  };
}
