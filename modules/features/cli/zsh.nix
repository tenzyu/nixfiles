{
  flake.modules.nixos.zsh = {
    config,
    pkgs,
    lib,
    helpers,
    ...
  }: {
    config = lib.mkIf config.local.features.zsh.enable {
      programs.zsh.enable = lib.mkDefault true;
      environment.pathsToLink = lib.mkDefault ["/share/zsh"];
      environment.shells = lib.mkDefault [pkgs.zsh];
      environment.enableAllTerminfo = lib.mkDefault true;
      # Reuse the existing enabled-user/feature selection contract.
      users.users = helpers.mapUsersWithFeature "zsh" config (_name: _user: {
        shell = pkgs.zsh;
      });
    };
  };

  flake.modules.homeManager.zsh = {
    config,
    osConfig ? null,
    lib,
    ...
  }: let
    editor = config.home.sessionVariables.EDITOR or null;
    hasGitUI = config.local.features.gitui.enable;
    hasGitTools = config.local.features.git-tools.enable;
    wifiCommand =
      if osConfig == null
      then
        if config.local.features.iwd.enable
        then "iwctl"
        else null
      else if osConfig.networking.networkmanager.enable
      then "nmtui"
      else if osConfig.networking.wireless.iwd.enable && !osConfig.networking.wireless.enable
      then "iwctl"
      else null;
  in {
    config = lib.mkIf config.local.features.zsh.enable {
      xdg.configFile."zsh/zshrc.d".source = ../../../assets/zshrc;

      programs.zsh = {
        enable = true;

        dotDir = "${config.xdg.configHome}/zsh";

        autosuggestion.enable = true;
        syntaxHighlighting.enable = true;

        history = {
          path = "${config.xdg.stateHome}/zsh/history";
          save = 1000000;
          size = 1000000;
        };

        shellAliases =
          {
            c = "clear";
            q = "exit";
            shutdown = "systemctl poweroff";
            update-grub = "sudo grub-mkconfig -o /boot/grub/grub.cfg";

            ls = "eza --color=always --long --git --no-filesize --icons=always --no-time --no-user --no-permissions";
            ll = "eza -al --icons=always";
            lt = "eza -a --tree --level=3 --icons=always";
            zed = "zeditor";
            wget = "wget --hsts-file='${config.xdg.dataHome}/wget-hsts'";
            grep = "rg";
            moe = "moree";
            fk = "thefuck";
            tk = "thefuck";
          }
          // lib.optionalAttrs (wifiCommand != null) {wifi = wifiCommand;}
          // lib.optionalAttrs (editor != null) {
            v = editor;
            vi = editor;
            vim = editor;
            n = editor;
          }
          // lib.optionalAttrs (hasGitUI || hasGitTools) {
            lg =
              if hasGitUI
              then "gitui"
              else "lazygit";
          }
          // lib.optionalAttrs config.programs.fastfetch.enable {nf = "fastfetch";}
          // lib.optionalAttrs config.programs.tmux.enable {
            ta = "tmux attach -t main";
            tn = "tmux new -As main";
            tls = "tmux ls";
          }
          // lib.optionalAttrs (config.programs.zoxide.enable && config.programs.zoxide.enableZshIntegration) {cd = "z";}
          // lib.optionalAttrs config.programs.yazi.enable {yy = "yazi";};

        initContent = ''
          for f in ${lib.escapeShellArg config.xdg.configHome}/zsh/zshrc.d/*(N); do
            [[ -f "$f" ]] && source "$f"
          done

          if [[ -t 1 && $(tty) == *"pts"* ]] && (( $+commands[fastfetch] )); then
            fastfetch --config examples/13
          fi
        '';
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
