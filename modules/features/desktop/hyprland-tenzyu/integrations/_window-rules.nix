{
  lib,
  application,
  module,
  rules,
}: let
  evaluate = enabled: hyprland:
    (lib.evalModules {
      modules = [
        {
          options.local.features.${application}.enable = lib.mkOption {
            type = lib.types.bool;
            default = false;
          };
          options.local.features.hyprland-tenzyu.enable = lib.mkOption {
            type = lib.types.bool;
            default = false;
          };
          options.wayland.windowManager.hyprland.settings.window_rule = lib.mkOption {
            type = lib.types.listOf lib.types.anything;
            default = [];
          };
          config.local.features = {
            ${application}.enable = enabled;
            hyprland-tenzyu.enable = hyprland;
          };
        }
        (import module).flake.modules.homeManager.${application}
      ];
    }).config.wayland.windowManager.hyprland.settings.window_rule;
in {
  expr = {
    neither = evaluate false false;
    application = evaluate true false;
    compositor = evaluate false true;
    both = evaluate true true;
  };
  expected = {
    neither = [];
    application = [];
    compositor = [];
    both = rules;
  };
}
