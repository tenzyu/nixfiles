{
  flake.modules.user.jay = {
    config,
    helpers,
    lib,
    pkgs,
    osConfig,
    ...
  }: let
    hasTerminal = helpers.featureEnabled "alacritty" config.local.features;
    terminal = lib.optionalString hasTerminal (lib.getExe config.local.alacritty.package);
    ime = osConfig.i18n.inputMethod;
    imeRemote = lib.optionalString (ime.enable && ime.type == "fcitx5") "${ime.package}/bin/fcitx5-remote";
    rofi = config.local.rofi.package;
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
        + builtins.readFile ../app-cpu-weight.sh;
    };
    rofiActions = pkgs.writeShellApplication {
      name = "jay-rofi-actions";
      runtimeInputs =
        [rofi osConfig.local.jay.package pkgs.xdg-utils]
        ++ lib.optional scoped appWeight;
      text =
        ''
          NIXFILES_FLAKE_PATH=${lib.escapeShellArg (
            if config.local.context.flakePath == null
            then ""
            else config.local.context.flakePath
          )}
          terminal=${lib.escapeShellArg terminal}
          ime_remote=${lib.escapeShellArg imeRemote}
          scope_prefix=(${lib.escapeShellArgs scope.argv})
        ''
        + builtins.readFile ../rofi-actions.sh;
    };
    # Keep stock Rofi modes and D-Bus activation. Scope command launches
    # through app2unit without replacing desktop entries or app binaries.
    launch = mode: (
      [(lib.getExe rofi) "-show" mode "-replace"]
      ++ lib.optionals hasTerminal ["-terminal" terminal]
      ++ lib.optionals scoped [
        "-run-command"
        "${commandPrefix} {cmd}"
        "-run-shell-command"
        "${commandPrefix} {terminal} -e {cmd}"
      ]
    );
  in {
    config = lib.mkIf (config.local.features.jay.enable && helpers.featureEnabled "rofi" config.local.features) {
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
