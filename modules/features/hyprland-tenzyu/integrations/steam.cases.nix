{lib, ...}: {
  perSystem.frameworkSuites.integrations-steam.testRulesRequireBothFeatures = import ./_window-rules.nix {
    inherit lib;
    application = "steam";
    module = ./steam.nix;
    rules = let
      match = {class = "^(steam_app_.*)$";};
    in [
      {
        inherit match;
        immediate = true;
      }
      {
        inherit match;
        fullscreen = true;
      }
    ];
  };
}
