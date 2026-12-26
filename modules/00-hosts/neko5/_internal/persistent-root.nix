preservation: {
  config,
  lib,
  pkgs,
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
  claims =
    lib.concatMap (owner: let
      group = groups.${owner};
    in
      map (item: {
        inherit owner;
        path = item.directory or item.file;
      }) (getAllDirectories group ++ getAllFiles group)) (builtins.attrNames groups)
    ++ [
      {
        owner = "login";
        path = login;
      }
    ];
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
  early = directory: {
    inherit directory;
    inInitrd = true;
  };
  byStage = builtins.partition (item: item.inInitrd) directories;
  directoryArgs = entries: lib.escapeShellArgs (map (item: item.directory) entries);
  required =
    map (item: item.file) (builtins.filter (item: item.how == "bindmount") files)
    ++ [config.sops.age.keyFile login]
    ++ map (machine: machine.sshKey) (builtins.filter (machine: machine.sshKey != null) config.nix.buildMachines)
    ++ lib.optional (groups ? nix-cache-client) config.systemd.services.selector4nix.unitConfig.ConditionPathExists
    ++ lib.optional config.services.tailscale.enable "/var/lib/tailscale/tailscaled.state";
in {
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
      for dir in ${directoryArgs byStage.right}; do
        test -d "persist$dir" && test ! -L "persist$dir" || exit 1
      done
      for dir in ${directoryArgs byStage.wrong}; do
        test ! -L "persist$dir" || exit 1
        test ! -e "persist$dir" || test -d "persist$dir" || exit 1
      done
      for file in ${lib.escapeShellArgs required}; do
        test -f "persist$file" && test -s "persist$file" && test ! -L "persist$file" || exit 1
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
    preserveAt.system = {
      persistentStoragePath = "/persist";
      directories = map early ["/var/lib/nixos" "/var/lib/systemd/timers" "/var/log"];
      files = [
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
      ];
    };
  };
  assertions = [
    {
      assertion = lib.all (group: group.persistentStoragePath == "/persist" && group.users == {}) (builtins.attrValues groups);
      message = "System Preservation groups must use /persist and leave home to the home mount.";
    }
    {
      assertion = lib.all (a: lib.count (b: a.path == b.path || lib.hasPrefix (a.path + "/") b.path) claims == 1) claims;
      message = "Overlapping Preservation claims: ${builtins.toJSON claims}";
    }
  ];
  environment.systemPackages = [
    (pkgs.writeShellApplication {
      name = "persist";
      runtimeInputs = [pkgs.coreutils];
      text = ''
        exec ${pkgs.python3}/bin/python3 -I ${../../../../tools/operator/persist.py} "$@"
      '';
    })
  ];
  environment.etc."preservation.json".text = builtins.toJSON claims;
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
