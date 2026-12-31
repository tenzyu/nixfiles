{
  flake.modules.user.obs-studio = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.local.obsStudio;
  in {
    options.local.obsStudio = {
      package = lib.mkPackageOption pkgs "obs-studio" {};
      plugins = lib.mkOption {
        type = lib.types.listOf lib.types.package;
        default = [];
        description = "Plugins loaded by the OBS Studio package.";
      };
    };

    config = lib.mkIf config.local.features.obs-studio.enable {
      home.packages = [
        (pkgs.wrapOBS.override {obs-studio = cfg.package;} {inherit (cfg) plugins;})
      ];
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
