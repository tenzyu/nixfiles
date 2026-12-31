hosts:
builtins.mapAttrs (_: host: let
  inherit (host) config;
  inventory = config.environment.etc."preservation.json" or null;
in {
  system = config.system.build.toplevel.drvPath;
  homes =
    builtins.mapAttrs (name: _: config.systemd.units."nixfiles-profile-${name}.service".unit.drvPath)
    (config.local.profiles or {});
  claims =
    if inventory == null
    then []
    else builtins.fromJSON inventory.text;
})
hosts
