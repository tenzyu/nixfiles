{
  flake.modules.homeManager.jay = {
    config,
    helpers,
    lib,
    ...
  }: {
    config = lib.mkIf (config.local.features.jay.enable && helpers.featureEnabled "alacritty" config.local.features) {
      local.jay.applicationShortcuts.logo-Return = [(lib.getExe config.local.alacritty.package)];
    };
  };
}
