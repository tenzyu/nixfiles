{
  flake.modules.homeManager.chromium = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.chromium.enable {
      programs.chromium = {
        enable = true;
      };
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.chromium = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "chromium" config (_: _: {
        directories = [".config/chromium"];
      });
    };
  };
}
