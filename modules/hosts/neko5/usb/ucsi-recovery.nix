{
  flake.modules.nixos.neko5-hardware = {
    config,
    lib,
    pkgs,
    ...
  }: let
    enabled = config.local.features.neko5-hardware.enable;
    bootRecovery = config.local.features.neko5-hardware.ucsiBootRecovery;
    recover = pkgs.writeShellApplication {
      name = "neko5-ucsi-recover";
      runtimeInputs = [pkgs.python3 pkgs.systemd];
      text = ''
        exec python3 ${../../../../scripts/hardware/neko5-ucsi-recover.py} "$@"
      '';
    };
  in {
    options.local.features.neko5-hardware.ucsiBootRecovery =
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

  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      # The fixture exercises boot/switch reconciliation and late hub bind,
      # using the exact executable installed by the host module.
      neko5-ucsi-recovery =
        pkgs.runCommand "neko5-ucsi-recovery-test" {
          nativeBuildInputs = [pkgs.python3];
        } ''
          python3 ${../../../../tests/hardware/ucsi-recovery.py} ${../../../../scripts/hardware/neko5-ucsi-recover.py}
          touch "$out"
        '';
    };
  };
}
