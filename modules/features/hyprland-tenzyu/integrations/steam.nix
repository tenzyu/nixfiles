{
  flake.modules.user.steam = {
    config,
    helpers,
    lib,
    ...
  }: {
    config =
      lib.mkIf (
        config.local.features.steam.enable
        && helpers.featureEnabled "hyprland-tenzyu" config.local.features
      ) {
        local.hyprland.settings.window_rule = lib.mkAfter (map (effect: {
            match.class = "^(steam_app_.*)$";
            "${effect}" = true;
          }) [
            "immediate"
            "fullscreen"
          ]);
      };
  };
}
