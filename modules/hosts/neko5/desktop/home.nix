{
  config,
  lib,
  osConfig,
  ...
}: {
  local.waybar.settings = lib.mkIf (config.local.features.waybar.enable && osConfig.local.features.neko5-hardware.enable) {
    main.backlight.device = "intel_backlight";
  };

  # Reload on the next launch so activation never writes through managed links.
  xdg.configFile = {
    "waybar/config".enable = false;
    "waybar/style.css".enable = false;
  };
}
