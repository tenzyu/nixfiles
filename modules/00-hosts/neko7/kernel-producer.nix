{...}: {
  configurations.nixos.neko7.module = {config, pkgs, ...}: {
    systemd.timers.neko5-kernel = {
      wantedBy = ["timers.target"];
      timerConfig = {
        OnBootSec = "2min";
        OnUnitInactiveSec = "3min";
      };
    };

    systemd.services.neko5-kernel = {
      description = "Realise the neko5 kernel from tenzyu/nixfiles main";
      after = ["network-online.target" "nix-daemon.socket"];
      wants = ["network-online.target"];
      path = [config.nix.package pkgs.gitMinimal pkgs.coreutils pkgs.bash];
      environment = {
        NIX_REMOTE = "daemon";
        GIT_TERMINAL_PROMPT = "0";
        HOME = "/var/lib/neko5-kernel";
      };
      script = builtins.readFile ../../../scripts/ci/produce-kernel.sh;
      serviceConfig = {
        Type = "oneshot";
        DynamicUser = true;
        StateDirectory = "neko5-kernel";
        WorkingDirectory = "/var/lib/neko5-kernel";
        TimeoutStartSec = "4h";
        NoNewPrivileges = true;
        PrivateTmp = true;
        ProtectHome = true;
        ProtectSystem = "strict";
        CapabilityBoundingSet = "";
      };
    };
  };
}
