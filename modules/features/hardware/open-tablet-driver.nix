{
  flake.modules.nixos.open-tablet-driver = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.open-tablet-driver.enable {
      hardware.opentabletdriver = {
        enable = true;
        daemon.enable = true;
      };
    };
  };

  flake.modules.nixos._home-state = {
    config,
    lib,
    ...
  }: {
    preservation.preserveAt.open-tablet-driver = lib.mkIf (config.hardware.opentabletdriver.enable) {
      persistentStoragePath = "/persist";
      users =
        lib.mapAttrs (_: _: {
          directories = [".config/OpenTabletDriver"];
        })
        config.home-manager.users;
    };
  };
}
