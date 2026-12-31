{
  flake.modules.user.jay = {
    config,
    helpers,
    lib,
    ...
  }: {
    config = lib.mkIf (config.local.features.jay.enable && helpers.featureEnabled "alacritty" config.local.features) {
      local.alacritty.jayCompat = true;
      local.jay.applicationShortcuts.logo-Return = [(lib.getExe config.local.alacritty.package)];
    };
  };
}
