{inputs}:
(inputs.nixpkgs.lib.nixosSystem {
  system = "x86_64-linux";
  modules = [
    inputs.sops-nix.nixosModules.sops
    (import ./persistent-root.nix {
      device = "/dev/vda";
      preservation = inputs.preservation.nixosModules.default;
    })
    ({pkgs, ...}: {
      system.stateVersion = "26.11";
      boot.loader.grub.enable = false;
      boot.initrd.availableKernelModules = ["virtio_pci" "virtio_blk"];
      boot.kernelParams = ["console=ttyS0"];
      networking.hostName = "trial";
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
