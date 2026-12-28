{self, ...}: let
  history = {
    path = "\${XDG_STATE_HOME:-$HOME/.local/state}/zsh/history";
    size = 1000000;
  };
  zsh = themed: import ./_zsh/package.nix {inherit self history themed;};
in {
  flake.wrappers.zsh = zsh true;
  flake.wrappers.zsh-plain = zsh false;

  flake.modules.nixos.zsh = {
    config,
    lib,
    helpers,
    ...
  }: let
    accounts = helpers.mapUsersWithFeature "zsh" config (name: _: let
      package = config.home-manager.users.${name}.programs.zsh.package;
    in {
      # A shell derivation would also install every user's bin/zsh in the system profile.
      shell = "${package}${package.shellPath}";
    });
  in {
    config = lib.mkIf config.local.features.zsh.enable {
      programs.zsh.enable = lib.mkDefault true;
      environment.pathsToLink = lib.mkDefault ["/share/zsh"];
      environment.shells = lib.unique (map (account: account.shell) (lib.attrValues accounts));
      environment.enableAllTerminfo = lib.mkDefault true;
      users.users = accounts;
    };
  };

  flake.modules.homeManager.zsh = {
    config,
    osConfig ? null,
    pkgs,
    helpers,
    lib,
    ...
  }: let
    apps = self.packages.${pkgs.stdenv.hostPlatform.system};
    cfg = config.programs.zsh;
    theme = config.catppuccin.zsh-syntax-highlighting;
    session = "${config.home.sessionVariablesPackage}/etc/profile.d/hm-session-vars.sh";
    customConfig = config.xdg.configHome != "${config.home.homeDirectory}/.config";
    customState = config.xdg.stateHome != "${config.home.homeDirectory}/.local/state";
    aliases = lib.mapAttrsToList (name: value: "alias -- ${lib.escapeShellArg "${name}=${value}"}") cfg.shellAliases;
    editor = config.home.sessionVariables.EDITOR or null;
    wifiCommand =
      if osConfig == null
      then
        if helpers.featureEnabled "iwd" config.local.features
        then "iwctl"
        else null
      else if osConfig.networking.networkmanager.enable
      then "nmtui"
      else if osConfig.networking.wireless.iwd.enable && !osConfig.networking.wireless.enable
      then "iwctl"
      else null;
  in {
    config = lib.mkIf config.local.features.zsh.enable {
      home.packages = [cfg.package (lib.lowPrio pkgs.nix-zsh-completions)];
      home.sessionVariables = lib.mkIf (!config.xdg.enable) {
        XDG_CONFIG_HOME = lib.mkIf customConfig (lib.mkDefault config.xdg.configHome);
        XDG_DATA_HOME = lib.mkIf (config.xdg.dataHome != "${config.home.homeDirectory}/.local/share") (lib.mkDefault config.xdg.dataHome);
        XDG_STATE_HOME = lib.mkIf customState (lib.mkDefault config.xdg.stateHome);
      };
      home.file =
        {
          ".zshenv".text = ''
            export ZDOTDIR=${lib.escapeShellArg cfg.package.ZDOTDIR}
            source "$ZDOTDIR/.zshenv"
          '';
          ".config/zsh/session.zsh" = lib.mkIf customConfig {source = session;};
        }
        // lib.listToAttrs (map (plugin:
            lib.nameValuePair "${cfg.dotDir}${lib.optionalString (cfg.dotDir == config.home.homeDirectory) "/.zsh"}/plugins/${plugin.name}" {source = plugin.src;})
          cfg.plugins);
      xdg.configFile."zsh/session.zsh".source = session;
      xdg.configFile."zsh/interactive.zsh".text = cfg.initContent;

      programs.zsh = {
        package =
          if helpers.featureEnabled "catppuccin" config.local.features && config.catppuccin.enable && theme.enable && theme.flavor == "mocha"
          then apps.zsh
          else apps.zsh-plain;

        # HM contributes history to initContent even with its rc writer disabled.
        inherit history;
        initContent = lib.mkMerge [
          (lib.mkOrder 950 "setopt ${lib.escapeShellArgs cfg.setOptions}")
          (lib.mkOrder 1100 (lib.concatStringsSep "\n" aliases))
        ];

        shellAliases =
          lib.optionalAttrs (wifiCommand != null) {wifi = wifiCommand;}
          // lib.optionalAttrs (editor != null) {
            v = editor;
            vi = editor;
            vim = editor;
            n = editor;
          }
          // lib.optionalAttrs (helpers.featureEnabled "fastfetch" config.local.features || config.programs.fastfetch.enable) {nf = "fastfetch";}
          // lib.optionalAttrs config.programs.tmux.enable {
            ta = "tmux attach -t main";
            tn = "tmux new -As main";
            tls = "tmux ls";
          }
          // lib.optionalAttrs (config.programs.zoxide.enable && config.programs.zoxide.enableZshIntegration) {cd = "z";}
          // lib.optionalAttrs config.programs.yazi.enable {yy = "yazi";};
      };
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.zsh = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "zsh" config (_: _: {
        directories = [".local/state/zsh"];
      });
    };
  };
}
