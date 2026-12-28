{lib, ...}: {
  perSystem = {
    adapterFixture,
    config,
    pkgs,
    ...
  }: let
    inherit (adapterFixture) active standaloneWith;
    inherit (config.packages) zsh zsh-plain;
    account = standaloneWith {
      local.features.zsh.enable = true;
      xdg.enable = false;
      xdg.configHome = "/fixture/alice/config";
      xdg.dataHome = "/fixture/alice/custom data";
      xdg.stateHome = "/fixture/alice/custom state";
      home.stateVersion = lib.mkForce "26.11";
      home.sessionVariables = {
        EDITOR = "fixture-editor";
        HISTFILE = "$HOME/bash-history";
      };
      programs = {
        zsh.plugins = [
          {
            name = "proof";
            src = pkgs.writeTextDir "proof.plugin.zsh" "typeset -g plugin_loaded=yes";
          }
        ];
        zoxide.enable = true;
        fzf.enable = true;
        yazi.enable = true;
        starship.enable = true;
        direnv.enable = true;
      };
    };
  in {
    checks.zsh =
      pkgs.runCommand "zsh-startup" {
        nativeBuildInputs = [pkgs.util-linux];
        THEMED = lib.getExe zsh;
        PLAIN = lib.getExe zsh-plain;
        NATIVE = lib.getExe pkgs.zsh;
        REDIRECT = account.home.file.".zshenv".source;
        BOOTSTRAP = account.home.file.".config/zsh/session.zsh".source;
        SESSION = account.xdg.configFile."zsh/session.zsh".source;
        PLUGIN = account.home.file."/fixture/alice/.zsh/plugins/proof".source;
        INTERACTIVE = account.xdg.configFile."zsh/interactive.zsh".source;
      } ''
        bash ${./_zsh/test-startup.sh}
        touch "$out"
      '';

    frameworkSuites.configurations = {
      testZshAccountSelection = let
        system =
          (active.extendModules {
            modules = [
              {
                local.users.alice.features = {
                  zsh.enable = true;
                  catppuccin.enable = true;
                };
              }
            ];
          }).config;
      in {
        expr = {
          plain = account.programs.zsh.package.outPath;
          installed = builtins.elem zsh-plain.outPath (map (p: p.outPath) account.home.packages);
          disabled = lib.intersectLists [zsh.outPath zsh-plain.outPath] (map (p: p.outPath) adapterFixture.embedded.home.packages);
          redirect = adapterFixture.embedded.home.file ? ".zshenv";
          login = system.users.users.alice.shell;
          registered = lib.elem system.users.users.alice.shell system.environment.shells;
        };
        expected = {
          plain = zsh-plain.outPath;
          installed = true;
          disabled = [];
          redirect = false;
          login = lib.getExe zsh;
          registered = true;
        };
      };

      testZshAliasesFollowOptionalPrograms = let
        aliases = enabled: let
          home =
            (active.extendModules {
              modules = [
                {
                  home-manager.users.alice = {
                    local.features = {
                      zsh.enable = true;
                      fastfetch.enable = enabled;
                    };
                    home.sessionVariables = lib.optionalAttrs enabled {EDITOR = "fixture-editor";};
                    programs = {
                      tmux.enable = enabled;
                      zoxide.enable = enabled;
                      yazi.enable = enabled;
                    };
                  };
                }
              ];
            }).config.home-manager.users.alice;
        in
          lib.getAttrs (lib.intersectLists ["ta" "tn" "tls" "nf" "cd" "yy" "v" "n"] (lib.attrNames home.programs.zsh.shellAliases)) home.programs.zsh.shellAliases;
      in {
        expr = {
          off = aliases false;
          on = aliases true;
        };
        expected = {
          off = {};
          on = {
            ta = "tmux attach -t main";
            tn = "tmux new -As main";
            tls = "tmux ls";
            nf = "fastfetch";
            cd = "z";
            yy = "yazi";
            v = "fixture-editor";
            n = "fixture-editor";
          };
        };
      };

      testStandaloneWifiAliasHasOneOwner = {
        expr = let
          wifi = features:
            (standaloneWith {
              local.features = features // {zsh.enable = true;};
            }).programs.zsh.shellAliases.wifi or null;
        in {
          selected = wifi {iwd.enable = true;};
          unspecified = wifi {};
        };
        expected = {
          selected = "iwctl";
          unspecified = null;
        };
      };
    };
  };
}
