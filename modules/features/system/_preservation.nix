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
  directories = lib.concatMap getAllDirectories (builtins.attrValues groups);
  files = lib.concatMap getAllFiles (builtins.attrValues groups);
  byStage = builtins.partition (item: item.inInitrd) directories;
  directoryArgs = entries: lib.escapeShellArgs (map (item: item.directory) entries);
  required =
    map (item: item.file) (builtins.filter (item: item.how == "bindmount") files)
    ++ lib.optional (login != null) login;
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
  # The host supplies the backing directory before any bind mounts are started.
  boot.initrd.systemd.services.check-state.script = ''
    require_file() {
      test -f "persist$1" && test -s "persist$1" && test ! -L "persist$1" || exit 1
    }
    for dir in ${directoryArgs byStage.right}; do
      test -d "persist$dir" && test ! -L "persist$dir" || exit 1
    done
    for dir in ${directoryArgs byStage.wrong}; do
      test ! -L "persist$dir" || exit 1
      test ! -e "persist$dir" || test -d "persist$dir" || exit 1
    done
    for file in ${lib.escapeShellArgs required}; do
      require_file "$file"
    done
    test "$(wc -c < persist/etc/machine-id)" -eq 33
    read -r id < persist/etc/machine-id
    [[ "$id" =~ ^[0-9a-f]{32}$ && "$id" != 00000000000000000000000000000000 ]]
  '';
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
