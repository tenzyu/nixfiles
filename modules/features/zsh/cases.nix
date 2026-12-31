{lib, ...}: {
  perSystem = {
    config,
    pkgs,
    ...
  }: let
    homeWith = config.frameworkTesting.homeWith;
    adapterFixture = config.frameworkTesting.adapterFixture;
    inherit (adapterFixture) active profileWith;
    inherit (config.packages) zsh zsh-plain;
    account = profileWith {
      local.features = {
        zsh.enable = true;
        zoxide.enable = true;
        fzf.enable = true;
        yazi.enable = true;
        starship.enable = true;
        opencode-direnv.enable = true;
      };
      # Exercise the shell integration without building a second Yazi wrapper.
      local.yazi.package = pkgs.writeShellScriptBin "yazi" ''
        [[ $1 == --cwd-file=* ]] || exit 1
        printf '%s\n' "$HOME" > "''${1#--cwd-file=}"
      '';
      xdg.configHome = "/fixture/alice/config";
      xdg.cacheHome = "/fixture/alice/cache";
      xdg.dataHome = "/fixture/alice/custom data";
      xdg.stateHome = "/fixture/alice/custom state";
      home.sessionPath = ["$HOME/custom bin"];
      home.sessionVariables = {
        EDITOR = "fixture-editor";
        HISTFILE = "$HOME/bash-history";
      };
      local.zsh.plugins = [
        {
          name = "proof";
          src = pkgs.writeTextDir "proof.plugin.zsh" "typeset -g plugin_loaded=yes";
        }
      ];
    };
  in {
    checks.zsh =
      pkgs.runCommand "zsh-startup" {
        nativeBuildInputs = [pkgs.util-linux];
        THEMED = lib.getExe zsh;
        PLAIN = lib.getExe zsh-plain;
        NATIVE = lib.getExe pkgs.zsh;
        EZA_BIN = "${lib.getBin config.packages.eza}/bin";
        RIPGREP_BIN = "${lib.getBin config.packages.ripgrep}/bin";
        REDIRECT = pkgs.writeText "zsh-redirect" account.home.file.".zshenv".text;
        BOOTSTRAP = account.home.file.".config/zsh/session.zsh".source;
        SESSION = account.xdg.configFile."zsh/session.zsh".source;
        PLUGIN = account.home.file.".zsh/plugins/proof".source;
        INTERACTIVE = pkgs.writeText "zsh-interactive" account.xdg.configFile."zsh/interactive.zsh".text;
      } ''
        bash ${./_zsh/test-startup.sh}
        HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/home/config" "$PLAIN" -ic 'y && [[ $PWD == $HOME ]]'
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
          plain = account.local.zsh.package.outPath;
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
          home = homeWith active "alice" {
            local.features = {
              zsh.enable = true;
              fastfetch.enable = enabled;
              tmux.enable = enabled;
              zoxide.enable = enabled;
              yazi.enable = enabled;
            };
            home.sessionVariables = lib.optionalAttrs enabled {EDITOR = "fixture-editor";};
          };
        in
          lib.getAttrs (lib.intersectLists ["ta" "tn" "tls" "nf" "cd" "yy" "v" "n"] (lib.attrNames home.local.zsh.shellAliases)) home.local.zsh.shellAliases;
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

      testZshWifiAliasFollowsHostNetworkOwner = {
        expr = let
          wifi = networking: let
            host = active.extendModules {modules = [{inherit networking;}];};
            profile = homeWith host "alice" {local.features.zsh.enable = true;};
          in
            profile.local.zsh.shellAliases.wifi or null;
        in {
          iwd = wifi {wireless.iwd.enable = true;};
          networkmanager = wifi {networkmanager.enable = true;};
          unspecified = wifi {};
        };
        expected = {
          iwd = "iwctl";
          networkmanager = "nmtui";
          unspecified = null;
        };
      };
    };
  };
}
