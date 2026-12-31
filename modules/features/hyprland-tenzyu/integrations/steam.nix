{
  flake.modules.user.steam = {
    config,
    lib,
    ...
  }: {
    config =
      lib.mkIf (
        config.local.features.steam.enable
        && config.local.features.hyprland-tenzyu.enable
      ) {
        local.hyprland.settings.window_rule =
          lib.mkAfter (map (effect: {
            match.class = "^(steam_app_.*)$";
            "${effect}" = true;
          }) [
            "immediate"
            "fullscreen"
          ]);
      };
  };
}
