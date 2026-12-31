{self, ...}: let
  history = {
    path = "\${XDG_STATE_HOME:-$HOME/.local/state}/zsh/history";
    size = 1000000;
  };
  historyOptions = "setopt HIST_FCNTL_LOCK HIST_IGNORE_DUPS HIST_IGNORE_SPACE SHARE_HISTORY NO_APPEND_HISTORY";
  historyInit = pkgs: cfg: ''
    HISTSIZE=${toString cfg.size}
    SAVEHIST=${toString cfg.save}
    HISTFILE="${cfg.path}"
    ${pkgs.coreutils}/bin/mkdir -p -- "''${HISTFILE:h}"
  '';
  zsh = themed:
    import ./_zsh/package.nix {
      inherit self themed;
      defaultHistory = pkgs: historyInit pkgs (history // {save = history.size;}) + historyOptions;
    };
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
      package = config.local.profiles.${name}.local.zsh.package;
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

  flake.modules.user.zsh = {
    config,
    osConfig,
    pkgs,
    helpers,
    lib,
    ...
  }: let
    apps = self.packages.${pkgs.stdenv.hostPlatform.system};
    cfg = config.local.zsh;
    theme = config.local.catppuccin.zsh-syntax-highlighting;
    themed = helpers.featureEnabled "catppuccin" config.local.features && config.local.catppuccin.enable && theme.enable;
    session = pkgs.writeText "zsh-session.zsh" config.home.sessionScript;
    customConfig = config.xdg.configHome != "${config.home.homeDirectory}/.config";
    aliases = lib.mapAttrsToList (name: value: "alias -- ${lib.escapeShellArg "${name}=${value}"}") cfg.shellAliases;
    pluginDir = ".zsh/plugins";
    editor = config.home.sessionVariables.EDITOR or null;
    wifiCommand =
      if osConfig.networking.networkmanager.enable
      then "nmtui"
      else if osConfig.networking.wireless.iwd.enable && !osConfig.networking.wireless.enable
      then "iwctl"
      else null;
  in {
    options.local.zsh = {
      package = lib.mkOption {
        type = lib.types.package;
        description = "Zsh wrapper installed for the account and selected as its login shell.";
      };
      history = {
        path = lib.mkOption {
          type = lib.types.str;
          default = history.path;
          description = "Shell-expanded path to Zsh history.";
        };
        size = lib.mkOption {
          type = lib.types.ints.unsigned;
          default = history.size;
          description = "Number of history entries kept in memory.";
        };
        save = lib.mkOption {
          type = lib.types.ints.unsigned;
          default = cfg.history.size;
          description = "Number of history entries saved to disk.";
        };
      };
      shellAliases = lib.mkOption {
        type = lib.types.attrsOf lib.types.str;
        default = {};
        description = "Aliases loaded in interactive Zsh sessions.";
      };
      initContent = lib.mkOption {
        type = lib.types.lines;
        default = "";
        description = "Ordered startup code loaded in interactive Zsh sessions.";
      };
      plugins = lib.mkOption {
        type = lib.types.listOf (lib.types.submodule ({config, ...}: {
          options = {
            name = lib.mkOption {type = lib.types.str;};
            src = lib.mkOption {type = lib.types.path;};
            file = lib.mkOption {
              type = lib.types.str;
              default = "${config.name}.plugin.zsh";
            };
          };
        }));
        default = [];
        description = "Plugin directories linked into the account and sourced by interactive Zsh.";
      };
    };

    config = lib.mkIf config.local.features.zsh.enable {
      home.packages = [cfg.package (lib.lowPrio pkgs.nix-zsh-completions)];
      home.file =
        {
          ".zshenv".text = ''
            export ZDOTDIR=${lib.escapeShellArg cfg.package.ZDOTDIR}
            source "$ZDOTDIR/.zshenv"
          '';
          ".config/zsh/session.zsh" = lib.mkIf customConfig {source = session;};
        }
        // lib.listToAttrs (map (plugin: lib.nameValuePair "${pluginDir}/${plugin.name}" {source = plugin.src;}) cfg.plugins);
      xdg.configFile."zsh/session.zsh".source = session;
      xdg.configFile."zsh/interactive.zsh".text = cfg.initContent;

      local.zsh = {
        package = lib.mkDefault (
          if themed && theme.flavor == "mocha"
          then apps.zsh
          else apps.zsh-plain
        );

        initContent = lib.mkMerge [
          (lib.mkOrder 900 (lib.concatMapStringsSep "\n" (plugin: ''
              path+=("$HOME/${pluginDir}/"${lib.escapeShellArg plugin.name})
              fpath+=("$HOME/${pluginDir}/"${lib.escapeShellArg plugin.name})
              if [[ -r "$HOME/${pluginDir}/"${lib.escapeShellArg "${plugin.name}/${plugin.file}"} ]]; then
                source "$HOME/${pluginDir}/"${lib.escapeShellArg "${plugin.name}/${plugin.file}"}
              fi
            '')
            cfg.plugins))
          (lib.mkOrder 910 (historyInit pkgs cfg.history))
          (lib.mkOrder 950 ''
            ${historyOptions}
            setopt NO_EXTENDED_HISTORY NO_HIST_EXPIRE_DUPS_FIRST NO_HIST_FIND_NO_DUPS NO_HIST_IGNORE_ALL_DUPS NO_HIST_SAVE_NO_DUPS
          '')
          (lib.mkIf themed (lib.mkOrder 950 ''
            source ${lib.escapeShellArg "${(self.lib.catppuccinSources pkgs).zsh-syntax-highlighting}/catppuccin_${theme.flavor}-zsh-syntax-highlighting.zsh"}
          ''))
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
          // lib.optionalAttrs (helpers.featureEnabled "fastfetch" config.local.features) {nf = "fastfetch";}
          // lib.optionalAttrs (helpers.featureEnabled "tmux" config.local.features) {
            ta = "tmux attach -t main";
            tn = "tmux new -As main";
            tls = "tmux ls";
          };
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
