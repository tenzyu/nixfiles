{...}: {
  flake.modules.homeManager.tty7 = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.tty7.enable {
      home.packages = [pkgs.tty7];
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.tty7 = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "tty7" config (_: _: {
        directories = [".config/tty7"];
      });
    };
  };
}
