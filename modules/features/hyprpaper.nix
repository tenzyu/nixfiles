{inputs, ...}: {
  flake.modules.user.hyprpaper = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.local.hyprpaper;
    wallpaperPath = "~/Pictures/wallpaper.png";
    unitConfig = pkgs.writeText "hyprpaper.conf" (inputs.wrappers.lib.generators.toHyprconf {
      attrs = cfg.settings;
      importantPrefixes = ["$" "monitor"];
    });
  in {
    options.local.hyprpaper = {
      package = lib.mkPackageOption pkgs "hyprpaper" {nullable = true;};
      settings = lib.mkOption {
        type = inputs.wrappers.lib.types.hyprConfValue;
        default = {};
      };
      systemdTarget = lib.mkOption {
        type = lib.types.str;
        default = "graphical-session.target";
      };
    };

    config = lib.mkIf config.local.features.hyprpaper.enable {
      local.hyprpaper.settings = {
        ipc = "off";
        splash = false;
        preload = [wallpaperPath];
        wallpaper = [",${wallpaperPath}"];
      };

      xdg.configFile."hypr/hyprpaper.conf" = lib.mkIf (cfg.settings != {}) {source = unitConfig;};
      systemd.user.services.hyprpaper = lib.mkIf (cfg.package != null) {
        Unit = {
          ConditionEnvironment = "WAYLAND_DISPLAY";
          Description = "hyprpaper";
          After = [cfg.systemdTarget];
          PartOf = [cfg.systemdTarget];
          X-Restart-Triggers = lib.optional (cfg.settings != {}) "${unitConfig}";
        };
        Service = {
          ExecStart = lib.getExe cfg.package;
          Restart = "always";
          RestartSec = "10";
        };
        Install.WantedBy = [cfg.systemdTarget];
      };
    };
  };
}
