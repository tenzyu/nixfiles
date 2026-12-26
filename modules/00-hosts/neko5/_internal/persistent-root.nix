{
  device,
  preservation,
  requiredFiles ? [],
}: {
  config,
  lib,
  ...
}: let
  volume = "/root/volume";
  sources = {
    nix = "nix";
    home = "home";
    tmp = "scratch";
    persist = "persist";
  };
  mounts = map (name: "sysroot-${name}.mount") (builtins.attrNames sources);
  state = config.preservation.preserveAt."/persist";
  layout = builtins.hashString "sha256" (builtins.toJSON {
    inherit device sources;
    inherit (state) directories files;
  });
  bind = name: {
    device = "${volume}/${name}";
    fsType = "none";
    options = ["bind"];
    depends = [volume];
    neededForBoot = true;
  };
  early = directory: {
    inherit directory;
    inInitrd = true;
  };
  private = directory: (early directory) // {mode = "0700";};
  hostKeys = lib.concatMap (key: [key.path "${key.path}.pub"]) config.services.openssh.hostKeys;
  required =
    hostKeys
    ++ requiredFiles
    ++ [
      config.sops.age.keyFile
      "/etc/machine-id"
      "/etc/login.yaml"
    ]
    ++ lib.optional config.services.tailscale.enable "/var/lib/tailscale/tailscaled.state";
in {
  imports = [preservation];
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
      "/" = lib.mkForce {
        device = "tmpfs";
        fsType = "tmpfs";
        options = ["mode=0755" "size=512M"];
      };
      ${volume} = {
        inherit device;
        fsType = "ext4";
        neededForBoot = true;
      };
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
    script = ''
      set -eu
      chmod 0700 /sysroot/root
      cd /sysroot${volume}
      for dir in ${lib.escapeShellArgs (builtins.attrValues sources)}; do
        test -d "$dir" && test ! -L "$dir" || exit 1
      done
      test -d nix/store
      test -d nix/var/nix/db
      test -d home/tenzyu
      for dir in ${lib.escapeShellArgs (map (entry: entry.directory) state.directories)}; do
        test -d "persist$dir" && test ! -L "persist$dir" || exit 1
      done
      for file in ${lib.escapeShellArgs required}; do
        test -f "persist$file"
        test -s "persist$file"
        test ! -L "persist$file"
      done
      test "$(wc -c < persist/etc/machine-id)" -eq 33
      read -r id < persist/etc/machine-id
      [[ "$id" =~ ^[0-9a-f]{32}$ && "$id" != 00000000000000000000000000000000 ]]
      chmod 0700 persist
      chmod 1777 scratch
    '';
  };
  preservation = {
    enable = true;
    preserveAt."/persist" = {
      directories =
        [
          (early "/var/lib/nixos")
          (early "/var/lib/systemd/timers")
          (early "/var/log")
          (private "/var/lib/sops-nix")
          (private "/root/.ssh")
        ]
        ++ lib.optional config.networking.wireless.iwd.enable (private "/var/lib/iwd")
        ++ lib.optional config.hardware.bluetooth.enable (private "/var/lib/bluetooth")
        ++ lib.optional config.services.tailscale.enable (private "/var/lib/tailscale");
      files =
        [
          {
            file = "/etc/machine-id";
            inInitrd = true;
            mode = "0444";
          }
          {
            file = "/var/lib/systemd/random-seed";
            how = "symlink";
            inInitrd = true;
            mode = "0600";
          }
        ]
        ++ map (file: {
          inherit file;
          inInitrd = true;
          mode =
            if lib.hasSuffix ".pub" file
            then "0644"
            else "0600";
        })
        hostKeys;
    };
  };
  environment.etc."neko5-state-layout".text = layout;
  system.preSwitchChecks.neko5State = ''
    if [[ "$2" != boot && $(cat /etc/neko5-state-layout 2>/dev/null || true) != "${layout}" ]]; then
      echo "Storage layout changed. Stage the boot entry and reboot." >&2
      exit 1
    fi
  '';
  systemd.suppressedSystemUnits = ["systemd-machine-id-commit.service"];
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
