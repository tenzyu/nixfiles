preservation: {
  config,
  lib,
  pkgs,
  utils,
  ...
}: let
  inherit (config.local.features.ephemeral-btrfs) enable loginUser rescueSpecialisation layoutFile preSwitchCheckName;
  # builtins.toFile already returns a store path; re-importing with builtins.path
  # changes its address under Nix and fails under iets.
  persistScript = builtins.toFile "persist.py" (
    builtins.replaceStrings [''"@layoutPath@"''] [(builtins.toJSON "etc/${layoutFile}")]
    (builtins.readFile ./_assets/persist.py)
  );
  loginSecret = "${loginUser}-password";
  device = config.fileSystems."/".device;
  deviceUnit = "${utils.escapeSystemdPath device}.device";
  layout = builtins.hashString "sha256" (builtins.toJSON {
    mounts = map (path: let
      fs = config.fileSystems.${path};
    in {
      inherit path;
      inherit (fs) device fsType options;
    }) ["/" "/persist" "/nix"];
    inherit (config.preservation) preserveAt;
  });
in {
  imports = [
    (import ../../../public/lib/preservation.nix {
      inherit preservation enable;
      credentials = {
        login = config.sops.secrets.${loginSecret}.sopsFile;
        sops-nix = config.sops.age.keyFile;
      };
    })
  ];
  options.local.features.ephemeral-btrfs.persistScript = lib.mkOption {
    type = lib.types.pathInStore;
    default = persistScript;
    readOnly = true;
    internal = true;
  };
  config = lib.mkIf enable {
    specialisation.${rescueSpecialisation} = {
      inheritParentConfig = false;
      configuration = import ./_rescue.nix {
        inherit device;
        modules = config.boot.initrd.availableKernelModules;
        params = lib.filter (lib.hasPrefix "console=") config.boot.kernelParams;
      };
    };
    boot.tmp = {
      useTmpfs = false;
      cleanOnBoot = true;
    };
    fileSystems."/persist".neededForBoot = true;
    fileSystems."/nix".neededForBoot = true;
    boot.initrd.systemd.initrdBin = [pkgs.btrfs-progs];
    boot.initrd.systemd.services.check-state = {
      before = ["sysroot.mount"];
      requiredBy = ["sysroot.mount"];
      requires = [deviceUnit];
      after = [deviceUnit];
      unitConfig.DefaultDependencies = false;
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = lib.mkMerge [
        (lib.mkOrder 300 ''
          set -eu
          mkdir -p /run/volume
          mount -t btrfs -o subvolid=5,compress=zstd:1,noatime ${lib.escapeShellArg device} /run/volume
          trap 'cd /; umount /run/volume' EXIT
          cd /run/volume
        '')
        (lib.mkBefore ''
          for dir in @root-blank @nix @persist; do
            test ! -L "$dir"
            btrfs subvolume show "$dir" >/dev/null
          done
          test "$(btrfs property get -t s @root-blank ro)" = ro=true
          test "$(stat -c %u:%g:%a @root-blank)" = 0:0:755
          entries=$(ls -A @root-blank)
          test -z "$entries"
          test -d @nix/store
          test -d @nix/var/nix/db
          chmod 0700 @persist
          cd @persist
        '')
        (lib.mkOrder 2000 ''
          cd /run/volume
          test ! -L @root
          if test -e @root; then
            btrfs subvolume delete --recursive @root
          fi
          btrfs subvolume snapshot @root-blank @root
        '')
      ];
    };
    environment.systemPackages = lib.mkBefore [
      (pkgs.writeShellApplication {
        name = "persist";
        runtimeInputs = [pkgs.coreutils];
        text = ''
          exec ${pkgs.python3}/bin/python3 -I ${persistScript} "$@"
        '';
      })
    ];
    environment.etc.${layoutFile}.text = layout;
    system.preSwitchChecks.${preSwitchCheckName} = ''
      if [[ "$2" != boot && $(</etc/${layoutFile}) != "${layout}" ]]; then
        echo "Storage layout changed. Stage the boot entry and reboot." >&2
        exit 1
      fi
    '';
    sops = {
      # The encrypted login file is provisioned on the disk, outside the flake.
      validateSopsFiles = false;
      age.keyFile = "/persist/var/lib/sops-nix/key.txt";
      secrets.${loginSecret} = {
        sopsFile = "/persist/etc/login.yaml";
        neededForUsers = true;
      };
    };
    users.mutableUsers = false;
    users.users.${loginUser}.hashedPasswordFile = config.sops.secrets.${loginSecret}.path;
  };
}
