{...}: {
  # USB reliability policy; no VID/PID or physical port allowlist.
  flake.modules.nixos.usb-power-policy = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.local.features.usb-power-policy;
    name = lib.types.strMatching "[A-Za-z0-9][A-Za-z0-9_.-]*";
    policy = pkgs.writeShellApplication {
      name = cfg.commandName;
      runtimeInputs = [pkgs.coreutils];
      text =
        builtins.replaceStrings ["@commandName@" "@sysfsRootVariable@"] [cfg.commandName cfg.sysfsRootVariable]
        (builtins.readFile ./_assets/usb-power-policy.sh);
    };
  in {
    options.local.features.usb-power-policy = {
      commandName = lib.mkOption {
        type = name;
        default = "usb-power-policy";
        description = "Name of the USB power policy command.";
      };
      unitName = lib.mkOption {
        type = name;
        default = cfg.commandName;
        description = "Name of the USB power policy systemd service without the unit suffix.";
      };
      description = lib.mkOption {
        type = lib.types.str;
        default = "Apply USB reliability-first power policy";
        description = "Description of the USB power policy systemd service.";
      };
      sysfsRootVariable = lib.mkOption {
        type = lib.types.strMatching "[A-Z_][A-Z0-9_]*";
        default = "USB_POLICY_SYSFS_ROOT";
        description = "Environment variable used to select a sysfs root for fixtures.";
      };
    };

    config = lib.mkIf cfg.enable {
      # Set the initial autosuspend delay before userspace starts. Hub/driver
      # defaults can override it, so enforce the final policy on bind as well.
      boot.kernelParams = ["usbcore.autosuspend=-1"];
      environment.systemPackages = [policy];

      # USB port objects do not emit independent device uevents (no bus/class).
      # Hub interface bind follows hub probe and creation of downstream ports.
      # Match every device/port, including external hubs added after boot.
      services.udev.extraRules = lib.mkBefore ''
        ACTION=="add|bind|change", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", RUN+="${lib.getExe policy} device /sys%p"
        ACTION=="add|bind|change", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_interface", DRIVER=="hub", RUN+="${lib.getExe policy} hub /sys%p"
        ACTION=="add|bind|change", SUBSYSTEM=="pci", ATTR{class}=="0x0c0330", RUN+="${lib.getExe policy} controller /sys%p"
      '';

      # Reconcile existing devices on boot and switch, not just new hotplugs.
      # No persistent worker or polling; normal system suspend is unaffected.
      systemd.services.${cfg.unitName} = {
        inherit (cfg) description;
        wantedBy = ["multi-user.target"];
        after = ["systemd-udevd.service" "systemd-udev-trigger.service"];
        restartTriggers = [policy];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
          ExecStart = "${lib.getExe policy} apply";
        };
      };
    };
  };
}
