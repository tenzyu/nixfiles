{
  config,
  lib,
  osConfig,
  ...
}: {
  programs.waybar.settings = lib.mkIf (config.local.features.waybar.enable && osConfig.local.features.neko5-hardware.enable) {
    main.backlight.device = "intel_backlight";
  };

  # Reload on the next launch so activation never writes through managed links.
  xdg.configFile = {
    "mako/config".onChange = lib.mkForce "";
    "waybar/config" = {
      enable = false;
      onChange = lib.mkForce "";
    };
    "waybar/style.css" = {
      enable = false;
      onChange = lib.mkForce "";
    };
  };
}
