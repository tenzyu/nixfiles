{
  flake.modules.user.jay = {
    config,
    helpers,
    lib,
    pkgs,
    osConfig,
    ...
  }: let
    hasRofi = helpers.featureEnabled "rofi" config.local.features;
    picker = pkgs.writeShellApplication {
      name = "cclip-picker";
      runtimeInputs = [config.local.cclip.package osConfig.local.jay.package config.local.rofi.package pkgs.coreutils pkgs.util-linux pkgs.libnotify];
      # Lock the per-user runtime directory read-only. Opening the legacy
      # lock for output would truncate its target before flock runs.
      text =
        builtins.replaceStrings
        [''exec 9>"$XDG_RUNTIME_DIR/cclip-picker.lock"'']
        [''exec 9<"$XDG_RUNTIME_DIR"'']
        (builtins.readFile ../cclip-picker.sh);
    };
  in {
    config = lib.mkIf (config.local.features.jay.enable && helpers.featureEnabled "cclip" config.local.features) {
      local.jay.startupActions = [
        {
          type = "exec";
          exec = {
            prog = lib.getExe config.local.cclip.start;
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
          exec = [(lib.getExe picker)];
        };
    };
  };
}
