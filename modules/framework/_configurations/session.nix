{lib}: let
  string = value:
    if builtins.isBool value
    then lib.boolToString value
    else toString value;
  # Expand the account home in declared values and quote the rest as data.
  shellValue = value:
    lib.concatStringsSep ''"$HOME"'' (map lib.escapeShellArg (lib.splitString "$HOME" (string value)));
  exported = variables:
    lib.concatStringsSep "\n" (lib.mapAttrsToList (name: value:
        assert lib.assertMsg (builtins.match "[A-Za-z_][A-Za-z0-9_]*" name != null)
        "Invalid profile environment variable name '${name}'"; "export ${name}=${shellValue value}")
      (lib.filterAttrs (_: value: value != null) variables));
in {
  inherit string;
  shell = home: ''
    if [ "''${__NIXFILES_PROFILE_LOADED-}" != ${lib.escapeShellArg home.username} ]; then
      export __NIXFILES_PROFILE_LOADED=${lib.escapeShellArg home.username}
      ${exported home.sessionVariables}
      case ":$PATH:" in
        *:${lib.escapeShellArg "${home.profileDirectory}/bin"}:*) ;;
        *) export PATH=${lib.escapeShellArg "${home.profileDirectory}/bin"}:$PATH ;;
      esac
      case ":''${XDG_CONFIG_DIRS-}:" in
        *:${lib.escapeShellArg "${home.profileDirectory}/etc/xdg"}:*) ;;
        *) export XDG_CONFIG_DIRS=${lib.escapeShellArg "${home.profileDirectory}/etc/xdg"}:"''${XDG_CONFIG_DIRS:-/etc/xdg}" ;;
      esac
      case ":''${XDG_DATA_DIRS-}:" in
        *:${lib.escapeShellArg "${home.profileDirectory}/share"}:*) ;;
        *) export XDG_DATA_DIRS=${lib.escapeShellArg "${home.profileDirectory}/share"}:"''${XDG_DATA_DIRS:-/run/current-system/sw/share:/usr/local/share:/usr/share}" ;;
      esac
      ${lib.optionalString (home.sessionPath != []) ''
      export PATH=${lib.concatMapStringsSep ":" shellValue home.sessionPath}:$PATH
    ''}
    fi
  '';
}
