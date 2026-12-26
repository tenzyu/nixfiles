{lib, ...}: {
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
