{lib, ...}: {
  perSystem.frameworkSuites.integrations = let
    integrationModule = (import ./parsec.nix).flake.modules.homeManager.parsec;
    evaluate = parsec: hyprland:
      (lib.evalModules {
        modules = [
          ({lib, ...}: {
            options.local.features.parsec.enable = lib.mkOption {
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
              parsec.enable = parsec;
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
            match = {
              title = "^(Parsec)$";
              xwayland = true;
            };
            immediate = true;
          }
          {
            match = {
              title = "^(Parsec)$";
              xwayland = true;
            };
            fullscreen = true;
          }
          {
            match = {
              title = "^(Parsec)$";
              xwayland = true;
            };
            stay_focused = true;
          }
          {
            match = {
              title = "^(Parsec)$";
              xwayland = true;
            };
            no_initial_focus = true;
          }
          {
            match = {
              title = "^(Parsec)$";
              xwayland = true;
            };
            allows_input = true;
          }
          {
            match = {
              title = "^(Parsec)$";
              xwayland = true;
            };
            focus_on_activate = true;
          }
        ];
      };
    };
  };
}
