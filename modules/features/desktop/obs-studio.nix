{
  flake.modules.homeManager.obs-studio = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.obs-studio.enable {
      programs.obs-studio.enable = true;
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.obs-studio = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "obs-studio" config (_: _: {
        directories = [".config/obs-studio"];
      });
    };
  };
}
