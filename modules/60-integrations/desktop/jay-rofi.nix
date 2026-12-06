{
  flake.modules.homeManager.jay = {config, lib, pkgs, ...}: let
    hasTerminal = config.local.features.alacritty.enable;
    rofi = config.programs.rofi.package;
    scoped = config.local.features.app2unit.enable;
    appPrefix = [ (lib.getExe pkgs.app2unit) "-t" "scope" "-s" "app.slice" "-C" "--" ];
    commandPrefix = lib.concatStringsSep " " appPrefix;
    appWeight = pkgs.writeShellApplication {
      name = "app-cpu-weight";
      runtimeInputs = [rofi pkgs.systemd];
      text = builtins.readFile ../../../scripts/desktop/app-cpu-weight.sh;
    };
    rofiActions = pkgs.writeShellApplication {
      name = "jay-rofi-actions";
      runtimeInputs = [rofi pkgs.unstable.jay]
        ++ lib.optional hasTerminal config.programs.alacritty.package
        ++ lib.optional scoped appWeight;
      text = ''
        NIXFILES_FLAKE_PATH=${lib.escapeShellArg (if config.local.context.flakePath == null then "" else config.local.context.flakePath)}
        NIXFILES_APP2UNIT=${lib.escapeShellArg (if scoped then lib.getExe pkgs.app2unit else "")}
      '' + builtins.readFile ../../../scripts/desktop/rofi-actions.sh;
    };
    # Keep stock Rofi modes and D-Bus activation. Scope command launches
    # through app2unit without replacing desktop entries or app binaries.
    launch = mode: builtins.toJSON (
      [(lib.getExe rofi) "-show" mode "-replace"]
      ++ lib.optionals hasTerminal ["-terminal" "alacritty"]
      ++ lib.optionals scoped [
        "-run-command" "${commandPrefix} {cmd}"
        "-run-shell-command" "${commandPrefix} {terminal} -e {cmd}"
      ]
    );
  in {
    config = lib.mkIf (config.local.features.jay.enable && config.local.features.rofi.enable) {
      home.packages = [rofiActions] ++ lib.optional scoped appWeight;
      local.jay.shortcuts = {
        logo-space = ''{ type = "exec", exec = ${launch "drun"} }'';
        logo-r = ''{ type = "exec", exec = ${launch "run"} }'';
        logo-shift-space = ''{ type = "exec", exec = ["${lib.getExe rofiActions}", "desktop"] }'';
      } // lib.optionalAttrs hasTerminal {
        logo-shift-r = ''{ type = "exec", exec = ["${lib.getExe rofiActions}", "custom"] }'';
      };
    };
  };
}
