{
  device,
  modules,
  params,
}: {pkgs, ...}: {
  system.stateVersion = "26.11";
  nixpkgs.hostPlatform = "x86_64-linux";
  boot.loader.grub.enable = false;
  boot.initrd.availableKernelModules = modules;
  boot.kernelParams = params;
  networking.hostName = "rescue";
  networking.useDHCP = false;
  networking.useNetworkd = false;
  nix.enable = false;
  documentation.enable = false;
  environment.systemPackages = [pkgs.util-linux pkgs.btrfs-progs pkgs.e2fsprogs pkgs.gnupg pkgs.zstd];
  fileSystems = {
    "/" = {
      device = "tmpfs";
      fsType = "tmpfs";
      options = ["mode=0755" "size=512M"];
    };
    "/root/volume" = {
      inherit device;
      fsType = "btrfs";
      neededForBoot = true;
      options = ["ro" "rescue=nologreplay" "subvolid=5"];
    };
    "/nix/store" = {
      device = "/root/volume/nix/store";
      fsType = "none";
      options = ["bind" "ro"];
      depends = ["/root/volume"];
      neededForBoot = true;
    };
  };
  users.mutableUsers = false;
  users.users.root.hashedPasswordFile = "/root/volume/rescue/password.hash";
  system.preSwitchChecks.offlineOnly = ''
    echo "Select the offline rescue entry at boot." >&2
    exit 1
  '';
}
