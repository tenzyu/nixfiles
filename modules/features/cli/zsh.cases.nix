{
  lib,
  self,
  ...
}: {
  perSystem = {adapterFixture, ...}: let
    inherit (adapterFixture) active;
  in {
    frameworkSuites.configurations = {
      testZshAliasesFollowOptionalPrograms = let
        aliases = enabled: let
          home =
            (active.extendModules {
              modules = [
                {
                  home-manager.users.alice = {
                    local.features.zsh.enable = true;
                    local.features.gitui.enable = enabled;
                    home.sessionVariables = lib.optionalAttrs enabled {EDITOR = "fixture-editor";};
                    programs = {
                      tmux.enable = enabled;
                      fastfetch.enable = enabled;
                      zoxide.enable = enabled;
                      yazi.enable = enabled;
                    };
                  };
                }
              ];
            }).config.home-manager.users.alice;
        in
          lib.getAttrs (lib.intersectLists ["lg" "ta" "tn" "tls" "nf" "cd" "yy" "v" "n"] (lib.attrNames home.programs.zsh.shellAliases)) home.programs.zsh.shellAliases;
      in {
        expr = {
          off = aliases false;
          on = aliases true;
        };
        expected = {
          off = {};
          on = {
            lg = "gitui";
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
          wifi = enabled:
            (self.debug.extendModules {
              modules = [
                {
                  configurations.homeManager.wifi-fixture.module = {
                    home = {
                      username = "alice";
                      homeDirectory = "/fixture/alice";
                    };
                    home.stateVersion = "25.11";
                    local.features = {
                      zsh.enable = true;
                      iwd.enable = enabled;
                    };
                  };
                }
              ];
            }).config.flake.homeConfigurations.wifi-fixture.config.programs.zsh.shellAliases.wifi or null;
        in {
          selected = wifi true;
          unspecified = wifi false;
        };
        expected = {
          selected = "iwctl";
          unspecified = null;
        };
      };
      testHostZshLoginShells = {
        expr =
          lib.mapAttrs (name: host: {
            zshXdgConfig = host.config.home-manager.users.tenzyu.xdg.configFile ? "zsh/zshrc.d";
            selection = host.config.local.users.tenzyu.features.zsh.enable;
            systemFeature = host.config.local.features.zsh.enable;
            systemProgram = host.config.programs.zsh.enable;
            home = host.config.home-manager.users.tenzyu.programs.zsh.enable;
            shell = lib.getName host.config.users.users.tenzyu.shell;
          })
          (lib.getAttrs ["neko5" "neko6" "neko7"] self.nixosConfigurations);
        expected = {
          neko5 = {
            zshXdgConfig = true;
            selection = true;
            systemFeature = true;
            systemProgram = true;
            home = true;
            shell = "zsh";
          };
          neko6 = {
            zshXdgConfig = true;
            selection = null;
            systemFeature = false;
            systemProgram = false;
            home = true;
            shell = "bash-interactive";
          };
          neko7 = {
            zshXdgConfig = true;
            selection = true;
            systemFeature = true;
            systemProgram = true;
            home = true;
            shell = "zsh";
          };
        };
      };
    };
  };
}
