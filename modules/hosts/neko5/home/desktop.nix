{
  config,
  lib,
  ...
}: let
  # Select the profile's policy-wrapped Firefox and GPU-configured osu! launcher.
  launcher = name: let
    package =
      lib.findFirst (p: lib.getName p == name)
      (throw "Missing desktop launcher: ${name}")
      config.home.packages;
  in
    lib.getExe' package name;
in {
  # Physical panel and personal application bindings.
  local.jay = {
    output = {
      connector = "eDP-1";
      width = 1366;
      height = 768;
      scale = 1.0;
      # osu! EGL did not request tearing; variant3 stayed at 60 sync flips/s.
      # Variant2 + osu!-scoped noccs sustained 480 async flips/s on this panel.
      # Other fullscreen apps may fall back to sync if their buffers are incompatible.
      tearingMode = "variant2";
    };
    applicationShortcuts = {
      logo-b = lib.mkIf config.local.features.firefox.enable [(launcher "firefox")];
      logo-o = lib.mkIf config.local.features.osu-lazer.enable [(launcher "osu-lazer")];
    };
  };
  # Preserve direct scanout while avoiding the Gen9 CCS async-flip rejection.
  local.osuLazer.disableIntelCcs = true;
  local.zex.defaultFileManager = true;

  local.waybar.settings = lib.mkIf config.local.features.waybar.enable {
    main.backlight.device = "intel_backlight";
  };

  # Reload on the next launch so activation never writes through managed links.
  xdg.configFile = {
    "waybar/config".enable = false;
    "waybar/style.css".enable = false;
  };
}
