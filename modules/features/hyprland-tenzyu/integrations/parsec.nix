{
  flake.modules.user.parsec = {
    config,
    helpers,
    lib,
    ...
  }: let
    match = {
      title = "^(Parsec)$";
      xwayland = true;
    };
  in {
    config =
      lib.mkIf (
        config.local.features.parsec.enable
        && helpers.featureEnabled "hyprland-tenzyu" config.local.features
      ) {
        # Keep independent ordered rules; one rule with six effects would
        # change the evaluated list and could affect precedence.
        local.hyprland.settings.window_rule = lib.mkAfter (map (effect: {
            inherit match;
            "${effect}" = true;
          }) [
            "immediate"
            "fullscreen"
            "stay_focused"
            "no_initial_focus"
            "allows_input"
            "focus_on_activate"
          ]);
      };
  };
}
