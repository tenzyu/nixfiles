{self, ...}: {
  flake.modules.nixos.bluetooth = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.bluetooth.enable {
      preservation.preserveAt.bluetooth = lib.mkIf (config.preservation.enable && config.hardware.bluetooth.enable) {
        persistentStoragePath = "/persist";
        directories = [
          {
            directory = "/var/lib/bluetooth";
            mode = "0700";
          }
        ];
      };

      services.blueman.enable = lib.mkDefault true;
      hardware.bluetooth = {
        enable = lib.mkDefault true;
        powerOnBoot = lib.mkDefault true;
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
      bluetooth-preservation = import ../../../tests/hardware/preservation-owner.nix {
        inherit lib pkgs;
        host = self.nixosConfigurations.neko5;
        owner = "bluetooth";
        path = "/var/lib/bluetooth";
      };
    };
  };
}
