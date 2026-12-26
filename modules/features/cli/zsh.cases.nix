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
    };
  };
}
