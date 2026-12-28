{...}: {
  flake.modules.homeManager.jay = {
    config,
    helpers,
    lib,
    pkgs,
    osConfig,
    ...
  }: let
    cclip = pkgs.cclip;
    hasRofi = helpers.featureEnabled "rofi" config.local.features;
    picker = pkgs.writeShellApplication {
      name = "cclip-picker";
      runtimeInputs = [cclip osConfig.local.jay.package config.local.rofi.package pkgs.coreutils pkgs.util-linux pkgs.libnotify];
      text = builtins.readFile ../cclip-picker.sh;
    };
  in {
    config = lib.mkIf (config.local.features.jay.enable && helpers.featureEnabled "cclip" config.local.features) {
      local.jay.startupActions = [
        {
          type = "exec";
          exec = {
            prog = "cclip-start";
            args = [];
            privileged = true;
          };
        }
      ];
      home.packages = lib.optional hasRofi picker;
      local.jay.shortcuts.logo-v =
        lib.mkIf hasRofi
        {
          type = "exec";
          exec = ["cclip-picker"];
        };
    };
  };
}
