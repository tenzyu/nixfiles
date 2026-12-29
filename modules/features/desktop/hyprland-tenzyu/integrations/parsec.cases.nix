{lib, ...}: {
  perSystem.frameworkSuites.integrations.testRulesRequireBothFeatures = import ./_window-rules.nix {
    inherit lib;
    application = "parsec";
    module = ./parsec.nix;
    rules = let
      match = {
        title = "^(Parsec)$";
        xwayland = true;
      };
    in [
      {
        inherit match;
        immediate = true;
      }
      {
        inherit match;
        fullscreen = true;
      }
      {
        inherit match;
        stay_focused = true;
      }
      {
        inherit match;
        no_initial_focus = true;
      }
      {
        inherit match;
        allows_input = true;
      }
      {
        inherit match;
        focus_on_activate = true;
      }
    ];
  };
}
