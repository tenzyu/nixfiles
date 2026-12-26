{inputs}:
(inputs.nixpkgs.lib.nixosSystem {
  system = "x86_64-linux";
  modules = [
    inputs.sops-nix.nixosModules.sops
    inputs.preservation.nixosModules.default
    ../../modules/features/networking/_ssh-state.nix
    ../../modules/features/security/_sops-nix-state.nix
    (import ../../modules/hosts/neko5/storage/persistent-root.nix inputs.preservation)
    ({pkgs, ...}: {
      fileSystems."/root/volume" = {
        device = "/dev/vda";
        fsType = "btrfs";
        options = ["subvolid=5" "compress=zstd:1" "noatime"];
      };
      preservation.preserveAt.example = {
        persistentStoragePath = "/persist";
        directories = [
          {
            directory = "/var/lib/example";
            mode = "0700";
          }
        ];
      };
      system.stateVersion = "26.11";
      boot.loader.grub.enable = false;
      boot.initrd.availableKernelModules = ["virtio_pci" "virtio_blk"];
      boot.kernelParams = ["console=ttyS0"];
      networking.hostName = "state-vm";
      networking.useDHCP = false;
      services.openssh.enable = true;
      services.openssh.hostKeys = [
        {
          path = "/etc/ssh/ssh_host_ed25519_key";
          type = "ed25519";
        }
      ];
      users.users.tenzyu = {
        isNormalUser = true;
        extraGroups = ["wheel"];
      };
      sops.age.sshKeyPaths = [];
      sops.gnupg.sshKeyPaths = [];
      environment.systemPackages = [pkgs.util-linux];
      documentation.enable = false;
    })
  ];
}).config.system.build.toplevel
