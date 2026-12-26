preservation: {
  config,
  lib,
  ...
}: let
  volume = "/root/volume";
  device = config.fileSystems.${volume}.device;
  sources = {
    nix = "nix";
    home = "home";
    tmp = "scratch";
    persist = "persist";
  };
  mounts = map (name: "sysroot-${name}.mount") (builtins.attrNames sources);
  inherit (preservation.lib {inherit lib;}) getAllDirectories getAllFiles;
  groups = config.preservation.preserveAt;
  directories = lib.concatMap getAllDirectories (builtins.attrValues groups);
  files = lib.concatMap getAllFiles (builtins.attrValues groups);
  login = lib.removePrefix "/persist" config.sops.secrets.tenzyu-password.sopsFile;
  layout = builtins.hashString "sha256" (builtins.toJSON {
    inherit device sources;
    inherit (config.fileSystems.${volume}) fsType options;
    directories = lib.sortOn (item: item.directory) directories;
    files = lib.sortOn (item: item.file) files;
  });
  bind = name: {
    device = "${volume}/${name}";
    fsType = "none";
    options = ["bind"];
    depends = [volume];
    neededForBoot = true;
  };
in {
  imports = [
    (import ../../../features/system/_preservation.nix {inherit preservation login;})
  ];
  specialisation.neko5-rescue = {
    inheritParentConfig = false;
    configuration = import ./rescue.nix {
      inherit device;
      modules = config.boot.initrd.availableKernelModules;
      params = lib.filter (lib.hasPrefix "console=") config.boot.kernelParams;
    };
  };
  boot.tmp = {
    useTmpfs = false;
    cleanOnBoot = true;
  };
  fileSystems =
    lib.mapAttrs' (name: source: lib.nameValuePair "/${name}" (bind source)) sources
    // {
      "/" = {
        device = "tmpfs";
        fsType = "tmpfs";
        options = ["mode=0755" "size=512M"];
      };
      ${volume}.neededForBoot = true;
    };
  boot.initrd.systemd.services.check-state = {
    before = mounts;
    requiredBy = mounts;
    unitConfig = {
      DefaultDependencies = false;
      RequiresMountsFor = "/sysroot${volume}";
    };
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = lib.mkBefore ''
      set -eu
      chmod 0700 /sysroot/root
      cd /sysroot${volume}
      for dir in ${lib.escapeShellArgs (builtins.attrValues sources)}; do
        test -d "$dir" && test ! -L "$dir" || exit 1
      done
      test -d nix/store
      test -d nix/var/nix/db
      test -d home/tenzyu
      chmod 0700 persist
      chmod 1777 scratch
    '';
  };
  environment.etc."neko5-state-layout".text = layout;
  system.preSwitchChecks.neko5State = ''
    if [[ "$2" != boot && $(cat /etc/neko5-state-layout 2>/dev/null || true) != "${layout}" ]]; then
      echo "Storage layout changed. Stage the boot entry and reboot." >&2
      exit 1
    fi
  '';
  sops = {
    # The encrypted login file is provisioned on the disk, outside the flake.
    validateSopsFiles = false;
    age.keyFile = lib.mkDefault "/var/lib/sops-nix/key.txt";
    secrets.tenzyu-password = {
      sopsFile = "/persist/etc/login.yaml";
      neededForUsers = true;
    };
  };
  users.mutableUsers = false;
  users.users.tenzyu.hashedPasswordFile = config.sops.secrets.tenzyu-password.path;
}
