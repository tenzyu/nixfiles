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
}
