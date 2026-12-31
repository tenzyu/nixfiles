{
  lib,
  pkgs,
  ...
}: {
  boot.kernelPackages = lib.mkDefault pkgs.stable.linuxPackages;
  boot.initrd.availableKernelModules = ["nvme" "ata_piix" "uhci_hcd" "virtio_pci" "virtio_scsi" "sd_mod" "sr_mod"];
  boot.initrd.kernelModules = [];
  boot.kernelModules = ["kvm-amd"];
  boot.extraModulePackages = [];

  # Keep boot/shutdown output available on the Proxmox serial console.
  # The VM must expose serial0; kernel parameters do not create that device.
  boot.kernelParams = [
    "console=tty0"
    "console=ttyS0,115200n8"
  ];

  fileSystems."/" = {
    device = "/dev/disk/by-label/NEKO7_ROOT";
    fsType = "ext4";
  };

  fileSystems."/boot" = {
    device = "/dev/disk/by-label/NEKO7_ESP";
    fsType = "vfat";
    options = ["umask=0077"];
  };

  swapDevices = [];

  # Keep the firmware default previously supplied by the installer scan.
  hardware.enableRedistributableFirmware = lib.mkDefault true;

  networking.useDHCP = lib.mkDefault true;
  nixpkgs.hostPlatform = lib.mkDefault "x86_64-linux";
}
