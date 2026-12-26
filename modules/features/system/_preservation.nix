{
  preservation,
  credentials,
}: {
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (preservation.lib {inherit lib;}) getAllDirectories getAllFiles onlyBindMounts onlySymLinks;
  groups = config.preservation.preserveAt;
  directories = stage: group: let
    entries = getAllDirectories group;
  in
    onlyBindMounts stage entries ++ onlySymLinks stage entries;
  directoryArgs = stage:
    lib.escapeShellArgs (map (item: item.directory)
      (lib.concatMap (directories stage) (builtins.attrValues groups)));
  required =
    map (item: item.file) (lib.concatMap (group: let
      files = getAllFiles group;
    in
      onlyBindMounts true files ++ onlyBindMounts false files) (builtins.attrValues groups))
    ++ map (item: item.path) directFiles;
  claims =
    lib.concatMap (owner: let
      group = groups.${owner};
    in
      map (item: {
        inherit owner;
        path = item.directory or item.file;
      }) (directories true group ++ directories false group ++ getAllFiles group)) (builtins.attrNames groups)
    ++ directFiles;
  directFiles =
    lib.mapAttrsToList (owner: path: {
      inherit owner;
      path = lib.removePrefix "/persist" path;
    })
    credentials;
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
  # The host supplies the backing directory before any bind mounts are started.
  boot.initrd.systemd.services.check-state.script = ''
    require_file() {
      test -f ".$1" && test -s ".$1" && test ! -L ".$1" || exit 1
    }
    for dir in ${directoryArgs true}; do
      test -d ".$dir" && test ! -L ".$dir" || exit 1
    done
    for dir in ${directoryArgs false}; do
      test ! -L ".$dir" || exit 1
      test ! -e ".$dir" || test -d ".$dir" || exit 1
    done
    for file in ${lib.escapeShellArgs required}; do
      require_file "$file"
    done
    test "$(wc -c < ./etc/machine-id)" -eq 33
    read -r id < ./etc/machine-id
    [[ "$id" =~ ^[0-9a-f]{32}$ && "$id" != 00000000000000000000000000000000 ]]
  '';
  assertions = [
    {
      assertion = lib.all (group: group.persistentStoragePath == "/persist") (builtins.attrValues groups);
      message = "Preservation groups must use /persist.";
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
