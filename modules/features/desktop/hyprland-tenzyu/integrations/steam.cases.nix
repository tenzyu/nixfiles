{lib, ...}: {
  perSystem.frameworkSuites.integrations-steam = let
    integrationModule = (import ./steam.nix).flake.modules.homeManager.steam;
    evaluate = steam: hyprland:
      (lib.evalModules {
        modules = [
          ({lib, ...}: {
            options.local.features.steam.enable = lib.mkOption {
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
              steam.enable = steam;
              hyprland-tenzyu.enable = hyprland;
            };
          })
          integrationModule
        ];
      }).config.wayland.windowManager.hyprland.settings.window_rule;
  in {
    testRulesRequireBothFeatures = {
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
        both = [
          {
            match.class = "^(steam_app_.*)$";
            immediate = true;
          }
          {
            match.class = "^(steam_app_.*)$";
            fullscreen = true;
          }
        ];
      };
    };
  };
}
