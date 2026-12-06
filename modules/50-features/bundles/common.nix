{lib, ...}: {
  flake.modules.homeManager.common = {
    config,
    lib,
    ...
  }: let
    home = config.home.homeDirectory;
    vars = config.home.sessionVariables;
    goBin = vars.GOBIN or "${vars.GOPATH}/bin";
  in {
    config = lib.mkIf config.local.features.common.enable {
      home.sessionVariables = {
        CARGO_HOME = "${config.xdg.dataHome}/cargo";
        RUSTUP_HOME = "${config.xdg.dataHome}/rustup";
        NUGET_PACKAGES = "${config.xdg.cacheHome}/NuGetPackages";
        DOTNET_CLI_HOME = "${config.xdg.dataHome}/dotnet";
        NPM_CONFIG_CACHE = "${config.xdg.cacheHome}/npm";
        NPM_CONFIG_INIT_MODULE = "${config.xdg.configHome}/npm/config/npm-init.js";
        NODE_REPL_HISTORY = "${config.xdg.stateHome}/node_repl_history";
        GTK2_RC_FILES = "${config.xdg.configHome}/gtk-2.0/gtkrc";
        GOPATH = "${config.xdg.dataHome}/go";
        NPM_CONFIG_TMP = "${config.xdg.stateHome}/npm-runtime";
      };

      systemd.user.sessionVariables =
        builtins.intersectAttrs
        (lib.genAttrs ["CARGO_HOME" "RUSTUP_HOME" "NUGET_PACKAGES" "DOTNET_CLI_HOME" "NPM_CONFIG_CACHE" "NPM_CONFIG_INIT_MODULE" "NODE_REPL_HISTORY" "GTK2_RC_FILES" "GOPATH" "NPM_CONFIG_TMP" "GOBIN" "GOMODCACHE"] (_: null))
        vars;

      home.sessionPath = ["${home}/.local/bin" "${vars.CARGO_HOME}/bin" goBin];

      programs.git.settings.user = lib.mkDefault {
        name = config.local.user.name;
        email = config.local.user.email;
      };
    };
  };
}
