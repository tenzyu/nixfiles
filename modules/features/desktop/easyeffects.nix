{
  flake.modules.homeManager.easyeffects = {
    config,
    lib,
    helpers,
    pkgs,
    ...
  }: {
    config = lib.mkIf (config.local.features.easyeffects.enable && !(helpers.featureEnabled "splitcast-capture" config.local.features)) {
      # Installation only, not automatic DSP activation. Preserve the existing
      # exclusion when SplitCast owns capture and processing.
      home.packages = [pkgs.easyeffects];
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.easyeffects = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "easyeffects" config (_: _: {
        directories = [".config/easyeffects"];
      });
    };
  };
}
