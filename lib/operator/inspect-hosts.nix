hosts:
builtins.mapAttrs (_: host: let
  inherit (host) config;
  inventory = config.environment.etc."preservation.json" or null;
in {
  system = config.system.build.toplevel.drvPath;
  homes =
    builtins.mapAttrs (_: home: home.home.activationPackage.drvPath)
    (config.home-manager.users or {});
  claims =
    if inventory == null
    then []
    else builtins.fromJSON inventory.text;
})
hosts
