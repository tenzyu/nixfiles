{
  inputs,
  self,
  ...
}: {
  configurations.nixos.neko5.module = {config, ...}: let
    data = config.disko.devices.disk.system.content.partitions.root.content;
    mountOptions = ["compress=zstd:1" "noatime"];
  in {
    imports = [inputs.disko.nixosModules.disko];
    boot.loader.systemd-boot.configurationLimit = 1;

    disko.devices.disk.system = {
      type = "disk";
      device = "/dev/nvme0n1";
      content = {
        type = "gpt";
        # The ESP precedes the data partition on disk but occupies GPT slot 3.
        partitions = {
          root = {
            priority = 1;
            label = "root";
            uuid = "f0e07a4f-39ef-4429-8c03-7cabd94bfc8e";
            start = "999424";
            end = "484493311";
            type = "8300";
            content = {
              type = "btrfs";
              subvolumes = {
                "@root" = {
                  mountpoint = "/";
                  inherit mountOptions;
                };
                "@nix" = {
                  mountpoint = "/nix";
                  inherit mountOptions;
                };
                "@persist" = {
                  mountpoint = "/persist";
                  inherit mountOptions;
                };
              };
              postCreateHook = ''
                (
                  top=$(mktemp -d)
                  mount -t btrfs -o subvolid=5 "${data.device}" "$top"
                  trap 'cd /; umount "$top"; rmdir "$top"' EXIT
                  cd "$top"
                  ${builtins.readFile self.lib.ephemeralBtrfs.rootBlank}
                )
              '';
            };
          };
          swap = {
            priority = 2;
            label = "swap";
            uuid = "76db7bb7-6603-4c13-b77e-7f02a76872f9";
            start = "484493312";
            end = "500117503";
            type = "8200";
            content.type = "swap";
          };
          ESP = {
            priority = 3;
            label = "ESP";
            uuid = "105dba06-d6e5-4df1-8fcd-87aa376fef6a";
            start = "2048";
            end = "999423";
            type = "EF00";
            content = {
              type = "filesystem";
              format = "vfat";
              mountpoint = "/boot";
              mountOptions = ["fmask=0077" "dmask=0077"];
            };
          };
        };
      };
    };
  };
}
