{
  flake.modules.user.chromium = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.chromium.enable {
      home.packages = [pkgs.chromium];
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
