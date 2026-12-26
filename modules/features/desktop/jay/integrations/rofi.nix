{
  flake.modules.homeManager.jay = {
    config,
    lib,
    pkgs,
    osConfig,
    ...
  }: let
    hasTerminal = config.local.features.alacritty.enable;
    rofi = config.programs.rofi.package;
    inherit (config.local.app2unit) scope;
    scoped = scope.argv != [];
    commandPrefix = lib.escapeShellArgs scope.argv;
    appWeight = pkgs.writeShellApplication {
      name = "app-cpu-weight";
      runtimeInputs = [rofi pkgs.systemd];
      text =
        ''
          scope_slice=${lib.escapeShellArg scope.slice}
        ''
        + builtins.readFile ../../../../../scripts/desktop/app-cpu-weight.sh;
    };
    rofiActions = pkgs.writeShellApplication {
      name = "jay-rofi-actions";
      runtimeInputs =
        [rofi osConfig.local.jay.package]
        ++ lib.optional hasTerminal config.programs.alacritty.package
        ++ lib.optional scoped appWeight;
      text =
        ''
          NIXFILES_FLAKE_PATH=${lib.escapeShellArg (
            if config.local.context.flakePath == null
            then ""
            else config.local.context.flakePath
          )}
          scope_prefix=(${lib.escapeShellArgs scope.argv})
        ''
        + builtins.readFile ../../../../../scripts/desktop/rofi-actions.sh;
    };
    # Keep stock Rofi modes and D-Bus activation. Scope command launches
    # through app2unit without replacing desktop entries or app binaries.
    launch = mode: (
      [(lib.getExe rofi) "-show" mode "-replace"]
      ++ lib.optionals hasTerminal ["-terminal" "alacritty"]
      ++ lib.optionals scoped [
        "-run-command"
        "${commandPrefix} {cmd}"
        "-run-shell-command"
        "${commandPrefix} {terminal} -e {cmd}"
      ]
    );
  in {
    config = lib.mkIf (config.local.features.jay.enable && config.local.features.rofi.enable) {
      home.packages = [rofiActions] ++ lib.optional scoped appWeight;
      local.jay.shortcuts =
        {
          logo-space = {
            type = "exec";
            exec = launch "drun";
          };
          logo-r = {
            type = "exec";
            exec = launch "run";
          };
          logo-shift-space = {
            type = "exec";
            exec = ["${lib.getExe rofiActions}" "desktop"];
          };
        }
        // lib.optionalAttrs hasTerminal {
          logo-shift-r = {
            type = "exec";
            exec = ["${lib.getExe rofiActions}" "custom"];
          };
        };
    };
  };
}
