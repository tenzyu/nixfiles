{
  lib,
  application,
  module,
  rules,
}: let
  evaluate = enabled: hyprland:
    (lib.evalModules {
      specialArgs.helpers = import ../../../../public/lib/features.nix {inherit lib;};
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
          options.local.hyprland.settings.window_rule = lib.mkOption {
            type =
              with lib.types;
              let
                scalar = oneOf [str bool int float];
              in
                listOf (attrsOf (either scalar (attrsOf scalar)));
            default = [];
          };
          config.local.features = {
            ${application}.enable = enabled;
            hyprland-tenzyu.enable = hyprland;
          };
        }
        (import module).flake.modules.user.${application}
      ];
    }).config.local.hyprland.settings.window_rule;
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
