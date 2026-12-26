{inputs, ...}: {
  configurations.nixos.neko5.module = {
    config,
    lib,
    ...
  }: let
    cache = config.local.features.nix-cache-client.enable;
  in {
    imports = [
      (import ./_internal/persistent-root.nix {
        device = "/dev/disk/by-uuid/8b13885e-7098-4d56-8028-4b76e26badc5";
        preservation = inputs.preservation.nixosModules.default;
        requiredFiles =
          (map (machine: machine.sshKey) (builtins.filter (machine: machine.sshKey != null) config.nix.buildMachines))
          ++ lib.optional cache "/var/lib/nix-cache-client/nix.conf";
      })
    ];
    preservation.preserveAt."/persist".directories = lib.mkAfter (lib.optional cache {
      directory = "/var/lib/nix-cache-client";
      inInitrd = true;
    });
  };
  flake.modules.nixos.neko5-hardware = {
    config,
    lib,
    modulesPath,
    ...
  }: {
    imports = [
      (modulesPath + "/installer/scan/not-detected.nix")
    ];

    config = lib.mkIf config.local.features.neko5-hardware.enable {
      boot.initrd.availableKernelModules = [
        "xhci_pci"
        "ahci"
        "nvme"
        "sr_mod"
        "rtsx_pci_sdmmc"
      ];

      boot.initrd.kernelModules = [];
      boot.kernelModules = ["kvm-intel"];
      boot.extraModulePackages = [];

      fileSystems."/boot" = {
        device = "/dev/disk/by-uuid/A14C-F886";
        fsType = "vfat";
        options = ["fmask=0077" "dmask=0077"];
      };

      swapDevices = [
        {device = "/dev/disk/by-uuid/3781b9e2-45a4-4697-865f-e79bf30644f1";}
      ];

      nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
      hardware.cpu.intel.updateMicrocode = lib.mkDefault config.hardware.enableRedistributableFirmware;
    };
  };
}
