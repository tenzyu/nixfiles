{
  preservation,
  login ? null,
}: {
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (preservation.lib {inherit lib;}) getAllDirectories getAllFiles;
  groups = config.preservation.preserveAt;
  claims =
    lib.concatMap (owner: let
      group = groups.${owner};
    in
      map (item: {
        inherit owner;
        path = item.directory or item.file;
      }) (getAllDirectories group ++ getAllFiles group)) (builtins.attrNames groups)
    ++ lib.optional (login != null) {
      owner = "login";
      path = login;
    };
  early = directory: {
    inherit directory;
    inInitrd = true;
  };
in {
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
        exec ${pkgs.python3}/bin/python3 -I ${../../../tools/operator/persist.py} "$@"
      '';
    })
  ];
  environment.etc."preservation.json".text = builtins.toJSON claims;
  systemd.suppressedSystemUnits = ["systemd-machine-id-commit.service"];
}
