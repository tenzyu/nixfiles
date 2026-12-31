{
  inputs,
  self,
}:
(inputs.nixpkgs.lib.nixosSystem {
  system = "x86_64-linux";
  modules = [
    inputs.sops-nix.nixosModules.sops
    inputs.preservation.nixosModules.default
    ../../../../features/ssh/_ssh-state.nix
    ../../../../hosts/neko5/system/_state.nix
    self.modules.nixos.ephemeral-btrfs
    ({
      pkgs,
      lib,
      ...
    }: {
      options.local.features.ephemeral-btrfs.enable = lib.mkEnableOption "ephemeral Btrfs root";
      config = {
        # mkfs --rootdir runs as the sandbox user. Make the template inside the guest.
        boot.initrd.systemd.services.check-state.script = lib.mkOrder 400 ''
          if test -e provision; then
            chown 0:0 @nix @persist
            btrfs subvolume create @root
            ${builtins.readFile self.lib.ephemeralBtrfs.rootBlank}
            dest=@persist/home/tenzyu/.local/share/example
            mkdir -p "$dest"
            cp --reflink=always home/tenzyu/kept "$dest/kept"
            chown 1000:100 "$dest/kept"
            rm provision
          fi
        '';

        local.features.ephemeral-btrfs.enable = true;
        fileSystems = let
          mount = name: {
            device = "/dev/vda";
            fsType = "btrfs";
            options = ["subvol=@${name}" "compress=zstd:1" "noatime"];
          };
        in {
          "/" = mount "root";
          "/nix" = mount "nix";
          "/persist" = mount "persist";
        };
        preservation.preserveAt.example = {
          persistentStoragePath = "/persist";
          users.tenzyu.directories = [".local/share/example"];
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
          uid = 1000;
          extraGroups = ["wheel"];
        };
        sops.age.sshKeyPaths = [];
        sops.gnupg.sshKeyPaths = [];
        # Keep the fixture's util-linux ahead of the preservation tooling.
        environment.systemPackages = lib.mkOrder 400 [pkgs.util-linux];
        documentation.enable = false;
      };
    })
  ];
}).config.system.build.toplevel
