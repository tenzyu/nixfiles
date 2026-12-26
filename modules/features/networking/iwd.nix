{self, ...}: {
  flake.modules.nixos.iwd = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.iwd.enable {
      preservation.preserveAt.iwd = lib.mkIf config.preservation.enable {
        persistentStoragePath = "/persist";
        directories = [
          {
            directory = "/var/lib/iwd";
            inInitrd = true;
            mode = "0700";
          }
        ];
      };

      assertions = [
        {
          assertion = !config.networking.networkmanager.enable && !config.networking.wireless.enable;
          message = "Standalone iwd must be the sole Wi-Fi configuration authority.";
        }
      ];
      networking = {
        useDHCP = true;
        wireless.iwd = {
          enable = true;
          settings = {
            General.EnableNetworkConfiguration = true;
            Network = {
              EnableIPv6 = true;
              NameResolvingService = "resolvconf";
              RoutePriorityOffset = 300;
            };
          };
        };
        # iwd owns Wi-Fi IP configuration; dhcpcd only owns Ethernet.
        dhcpcd.allowInterfaces = ["en*" "eth*"];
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
      iwd-preservation = import ../../../tests/hardware/preservation-owner.nix {
        inherit lib pkgs;
        host = self.nixosConfigurations.neko5;
        owner = "iwd";
        path = "/var/lib/iwd";
      };
    };
  };
}
