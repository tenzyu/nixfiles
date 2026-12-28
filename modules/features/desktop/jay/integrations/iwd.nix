{
  flake.modules.homeManager.iwd = {
    config,
    helpers,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf (config.local.features.iwd.enable && helpers.featureEnabled "jay" config.local.features && helpers.featureEnabled "rofi" config.local.features) {
      home.packages = [pkgs.iwmenu];
      local.jay.applicationShortcuts.logo-n = [(lib.getExe pkgs.iwmenu) "-l" "rofi"];
    };
  };
}
