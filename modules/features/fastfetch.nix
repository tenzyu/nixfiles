{self, ...}: {
  flake.wrappers.fastfetch = {
    wlib,
    config,
    lib,
    ...
  }: {
    imports = [wlib.wrapperModules.fastfetch];
    runShell = [
      ''
        for arg in "$@"; do
          case "$arg" in
            -c|--config|--config=*|-c=*) exec ${lib.getExe config.package} "$@" ;;
          esac
        done
      ''
    ];
    settings = {
      logo = {
        padding = {
          top = 2;
        };
      };
      display = {
        separator = " ➜  ";
      };
      modules = [
        "break"
        "break"
        "break"
        {
          type = "os";
          key = "OS   ";
          keyColor = "31";
        }
        {
          type = "kernel";
          key = " ├  ";
          keyColor = "31";
        }
        {
          type = "packages";
          format = "system={nix-system}, user={nix-user}, total={nix-all}";
          key = " ├ 󰏖 ";
          keyColor = "31";
        }
        {
          type = "shell";
          key = " └  ";
          keyColor = "31";
        }
        "break"
        {
          type = "wm";
          key = "WM   ";
          keyColor = "32";
        }
        {
          type = "wmtheme";
          key = " ├ 󰉼 ";
          keyColor = "32";
        }
        {
          type = "icons";
          key = " ├ 󰀻 ";
          keyColor = "32";
        }
        {
          type = "cursor";
          key = " ├  ";
          keyColor = "32";
        }
        {
          type = "terminal";
          key = " ├ 󰞕 ";
          keyColor = "32";
        }
        {
          type = "terminalfont";
          key = " └  ";
          keyColor = "32";
        }
        "break"
        {
          type = "host";
          format = "{5} {1} Type {2}";
          key = "PC   ";
          keyColor = "33";
        }
        {
          type = "cpu";
          format = "{1} ({3}) @ {7} GHz";
          key = " ├  ";
          keyColor = "33";
        }
        {
          type = "gpu";
          format = "{1} {2} @ {12} GHz";
          key = " ├ 󰢮 ";
          keyColor = "33";
        }
        {
          type = "memory";
          key = " ├ 󰍛 ";
          keyColor = "33";
        }
        {
          type = "swap";
          key = " ├ 󰓡 ";
          keyColor = "33";
        }
        {
          type = "disk";
          key = " ├ 󰋊 ";
          keyColor = "33";
        }
        {
          type = "monitor";
          key = " └ 󰈠 ";
          keyColor = "33";
        }
        "break"
        "break"
      ];
    };
  };
  perSystem = {
    pkgs,
    config,
    ...
  }: {
    checks.fastfetch = pkgs.runCommand "fastfetch-display" {nativeBuildInputs = [config.packages.fastfetch];} ''
      export HOME="$TMPDIR/home" XDG_CONFIG_HOME="$TMPDIR/config" XDG_CACHE_HOME="$TMPDIR/cache"
      export XDG_DATA_HOME="$TMPDIR/data" XDG_STATE_HOME="$TMPDIR/state" XDG_RUNTIME_DIR="$TMPDIR/runtime"
      mkdir -p "$HOME" "$XDG_CONFIG_HOME" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME" "$XDG_RUNTIME_DIR"
      fastfetch --pipe true --logo none > summary
      grep -F ' ➜  ' summary
      fastfetch --config examples/13 --pipe true > greeting
      test -s greeting
      touch "$out"
    '';
  };
  flake.modules.user.fastfetch = {
    config,
    helpers,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.fastfetch.enable {
      home.packages = [self.packages.${pkgs.stdenv.hostPlatform.system}.fastfetch];
      local.zsh.shellAliases.nf = lib.mkIf (helpers.featureEnabled "zsh" config.local.features) "fastfetch";
    };
  };
}
