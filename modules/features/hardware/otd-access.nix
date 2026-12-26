{
  lib,
  self,
  ...
}: {
  flake.modules.nixos.otd-access = {
    config,
    lib,
    pkgs,
    ...
  }: {
    # TODO: rename
    config = lib.mkIf config.local.features.otd-access.enable {
      services.udev.packages = [
        (pkgs.writeTextFile {
          name = "wacom-browser-udev-rules";
          destination = "/etc/udev/rules.d/70-wacom-browser.rules";
          text = ''
            SUBSYSTEM=="hidraw", ATTRS{idVendor}=="056a", TAG+="uaccess"
            SUBSYSTEM=="usb", ENV{DEVTYPE}=="usb_device", ATTR{idVendor}=="0ac3", ATTR{idProduct}=="ff0f", TAG+="uaccess"
          '';
        })
        (pkgs.writeTextFile {
          name = "sayodevice-browser-udev-rules";
          destination = "/etc/udev/rules.d/70-sayodevice-browser.rules";
          text = ''
            # SayoDevice O3C (Normal HID + Bootloader)
            SUBSYSTEM=="hidraw", ATTRS{idVendor}=="8089", MODE="0660", TAG+="uaccess"
            SUBSYSTEM=="usb", ATTR{idVendor}=="8089", MODE="0660", TAG+="uaccess"

            # WCH CH32V307 native USB ISP bootloader (if flashing bare MCU)
            SUBSYSTEM=="usb", ATTR{idVendor}=="4348", ATTR{idProduct}=="55e0", MODE="0660", TAG+="uaccess"
            SUBSYSTEM=="usb", ATTR{idVendor}=="1a86", ATTR{idProduct}=="55e0", MODE="0660", TAG+="uaccess"
          '';
        })
      ];
    };
  };

  perSystem.frameworkSuites.configurations.testTabletBrowserRulesAreHostScoped = {
    expr = lib.mapAttrs (_: host: builtins.any (pkg: lib.hasInfix "wacom-browser-udev-rules" (toString pkg)) host.config.services.udev.packages) self.nixosConfigurations;
    expected = lib.mapAttrs (name: _: name == "neko5") self.nixosConfigurations;
  };
}
