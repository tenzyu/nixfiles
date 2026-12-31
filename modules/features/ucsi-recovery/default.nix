{
  flake.modules.nixos.ucsi-recovery = {
    config,
    lib,
    pkgs,
    ...
  }: let
    enabled = config.local.features.ucsi-recovery.enable;
    bootRecovery = config.local.features.ucsi-recovery.bootRecovery;
    recover = pkgs.writeShellApplication {
      name = "neko5-ucsi-recover";
      runtimeInputs = [pkgs.python3 pkgs.systemd];
      text = ''
        exec python3 ${./_assets/neko5-ucsi-recover.py} "$@"
      '';
    };
  in {
    options.local.features.ucsi-recovery.bootRecovery =
      lib.mkEnableOption "bounded boot-time UCSI recovery (only if USB-C charging/video are unused and interruption is acceptable)";
    config = lib.mkIf enabled {
      environment.systemPackages = [recover];
      systemd.services.neko5-ucsi-recovery = lib.mkIf bootRecovery {
        description = "Recover failed neko5 UCSI initialization";
        wantedBy = ["multi-user.target"];
        after = ["systemd-udev-trigger.service" "systemd-journald.service"];
        # Do not restart on a system switch. Type=exec does not block target
        # activation on the bounded recovery process.
        restartIfChanged = false;
        stopIfChanged = false;
        serviceConfig = {
          Type = "exec";
          RemainAfterExit = true;
          ExecStart = "${lib.getExe recover} --boot-policy";
        };
      };
    };
  };
}
