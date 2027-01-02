{
  flake.modules.nixos.ucsi-recovery = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.local.features.ucsi-recovery;
    hostName = config.networking.hostName;
    name = lib.types.strMatching "[A-Za-z0-9][A-Za-z0-9_.-]*";
    # builtins.toFile already returns a store path; re-importing with builtins.path
    # changes its address under Nix and fails under iets.
    script = builtins.toFile "${cfg.commandName}.py" (
      builtins.replaceStrings ["@hostName@" ''"@lockFile@"''] [hostName (builtins.toJSON "/run/lock/${cfg.lockName}")]
      (builtins.readFile ./_assets/ucsi-recover.py)
    );
    recover = pkgs.writeShellApplication {
      name = cfg.commandName;
      runtimeInputs = [pkgs.python3 pkgs.systemd];
      text = ''
        exec python3 ${script} "$@"
      '';
    };
  in {
    options.local.features.ucsi-recovery = {
      bootRecovery = lib.mkEnableOption "bounded boot-time UCSI recovery (only if USB-C charging/video are unused and interruption is acceptable)";
      commandName = lib.mkOption {
        type = name;
        default = "ucsi-recover";
        description = "Name of the UCSI recovery command.";
      };
      unitName = lib.mkOption {
        type = name;
        default = "ucsi-recovery";
        description = "Name of the boot recovery systemd service without the unit suffix.";
      };
      lockName = lib.mkOption {
        type = name;
        default = "${cfg.commandName}.lock";
        description = "Recovery lock file name under /run/lock.";
      };
      script = lib.mkOption {
        type = lib.types.pathInStore;
        default = script;
        readOnly = true;
        internal = true;
      };
    };
    config = lib.mkIf cfg.enable {
      environment.systemPackages = [recover];
      systemd.services.${cfg.unitName} = lib.mkIf cfg.bootRecovery {
        description = "Recover failed ${hostName} UCSI initialization";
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
