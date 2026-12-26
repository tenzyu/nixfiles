{...}: {
  flake.modules.homeManager.aviary = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.aviary.enable {
      home.packages = [pkgs.aviary];
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.aviary = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "aviary" config (_: _: {
        directories = [".config/aviary/accounts"];
      });
    };
  };
}
