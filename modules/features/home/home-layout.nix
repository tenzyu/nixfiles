{
  flake.modules.homeManager.home-layout = {
    config,
    lib,
    ...
  }: let
    vars = config.home.sessionVariables;
    sharedEnvironment = {
      CODEX_HOME = "${config.xdg.dataHome}/codex";
      GEMINI_CLI_HOME = "${config.xdg.dataHome}/gemini";
      BUN_INSTALL_CACHE_DIR = "${config.xdg.cacheHome}/bun/install";
      BUN_INSTALL = "${config.xdg.dataHome}/bun";
      CLAUDE_CONFIG_DIR = "${config.xdg.configHome}/claude";
    };
  in {
    config = lib.mkIf config.local.features.home-layout.enable {
      xdg.userDirs = {
        enable = true;
        createDirectories = true;
        documents = "${config.home.homeDirectory}/Documents";
        download = "${config.home.homeDirectory}/Downloads";
        music = "${config.home.homeDirectory}/Music";
        pictures = "${config.home.homeDirectory}/Pictures";
        videos = "${config.home.homeDirectory}/Videos";
        desktop = null;
        publicShare = null;
        templates = null;
      };

      home.sessionVariables =
        sharedEnvironment
        // {
          HISTFILE = "${config.xdg.stateHome}/bash/history";
        };
      home.sessionPath = ["${vars.BUN_INSTALL}/bin"];

      # GUI applications and user services inherit the same storage as shells.
      systemd.user.sessionVariables =
        builtins.intersectAttrs
        sharedEnvironment
        vars;
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    lib,
    ...
  }: {
    preservation.preserveAt.home-layout = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "home-layout" config (name: _: let
        home = config.home-manager.users.${name};
        inherit (home.xdg.userDirs) documents download music pictures videos;
      in {
        directories =
          map (lib.removePrefix (home.home.homeDirectory + "/"))
          [documents download music pictures videos];
      });
    };
  };
}
