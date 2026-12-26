{
  flake.modules.homeManager.iwd = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf (config.local.features.iwd.enable && config.local.features.jay.enable && config.local.features.rofi.enable) {
      home.packages = [pkgs.iwmenu];
      local.jay.applicationShortcuts.logo-n = [(lib.getExe pkgs.iwmenu) "-l" "rofi"];
    };
  };
}
