{self, ...}: {
  # Host-local reliability policy; no VID/PID or physical port allowlist.
  flake.modules.nixos.neko5-hardware = {
    config,
    lib,
    pkgs,
    ...
  }: let
    policy = pkgs.writeShellApplication {
      name = "neko5-usb-policy";
      runtimeInputs = [pkgs.coreutils];
      text = builtins.readFile ../../../../scripts/hardware/neko5-usb-policy.sh;
    };
  in {
    config = lib.mkIf config.local.features.neko5-hardware.enable {
      # Set the initial autosuspend delay before userspace starts. Hub/driver
      # defaults can override it, so enforce the final policy on bind as well.
      boot.kernelParams = ["usbcore.autosuspend=-1"];
      environment.systemPackages = [policy];

      # USB port objects do not emit independent device uevents (no bus/class).
      # Hub interface bind follows hub probe and creation of downstream ports.
      # Match every device/port, including external hubs added after boot.
      services.udev.extraRules = ''
        ACTION=="add|bind|change", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", RUN+="${lib.getExe policy} device /sys%p"
        ACTION=="add|bind|change", SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_interface", DRIVER=="hub", RUN+="${lib.getExe policy} hub /sys%p"
        ACTION=="add|bind|change", SUBSYSTEM=="pci", ATTR{class}=="0x0c0330", RUN+="${lib.getExe policy} controller /sys%p"
      '';

      # Reconcile existing devices on boot and switch, not just new hotplugs.
      # No persistent worker or polling; normal system suspend is unaffected.
      systemd.services.neko5-usb-policy = {
        description = "Apply neko5 USB reliability-first power policy";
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

  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: let
    hosts = self.nixosConfigurations;
    primary = self.nixosConfigurations.neko5.config;
    usbPolicy =
      lib.findFirst (p: lib.getName p == "neko5-usb-policy")
      (throw "Missing neko5 USB reliability policy")
      primary.environment.systemPackages;
  in {
    hostContracts = lib.optionalAttrs (system == "x86_64-linux") {
      neko5-usb-policy =
        lib.all (host: let
          c = hosts.${host}.config;
          enabled = host == "neko5";
        in
          (lib.elem "usbcore.autosuspend=-1" c.boot.kernelParams)
          == enabled
          && (c.systemd.services ? neko5-usb-policy) == enabled
          && (lib.hasInfix "neko5-usb-policy" c.services.udev.extraRules) == enabled)
        (lib.attrNames hosts)
        && primary.systemd.services.neko5-usb-policy.serviceConfig.ExecStart
        == "${lib.getExe usbPolicy} apply";
    };
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      neko5-usb-policy =
        pkgs.runCommand "neko5-usb-policy-test" {
          nativeBuildInputs = [pkgs.bash pkgs.coreutils pkgs.systemd];
        } ''
          bash ${../../../../tests/hardware/neko5-usb-policy.sh} ${lib.getExe usbPolicy}
          udevadm verify --resolve-names=late --no-style ${pkgs.writeText "99-neko5-usb-policy.rules" primary.services.udev.extraRules}
          touch "$out"
        '';
    };
  };
}
