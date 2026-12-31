{
  inputs,
  self,
  ...
}: {
  flake.wrappers.alacritty = {
    config,
    lib,
    pkgs,
    wlib,
    ...
  }: let
    themes = inputs.catppuccin.packages.${pkgs.stdenv.hostPlatform.system}.alacritty;
  in {
    imports = [wlib.wrapperModules.alacritty];
    options = {
      flavor = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = "mocha";
      };
      jay = lib.mkOption {
        type = lib.types.bool;
        default = true;
      };
    };
    config.flags."--config-file" = lib.mkForce null;
    config.runShell = [
      ''
        for arg in "$@"; do
          case "$arg" in
            -e|--command|--) break ;;
            --config-file|--config-file=*) exec ${lib.getExe config.package} "$@" ;;
          esac
        done
        set -- --config-file ${config.constructFiles.generatedConfig.path} "$@"
      ''
    ];
    config.env.FONTCONFIG_FILE = lib.mkIf pkgs.stdenv.hostPlatform.isLinux (pkgs.writeText "alacritty-fonts.conf" ''
      <fontconfig>
        <include ignore_missing="yes">/etc/fonts/fonts.conf</include>
        <dir>${pkgs.nerd-fonts.fira-code}/share/fonts</dir>
        <cachedir prefix="xdg">fontconfig</cachedir>
      </fontconfig>
    '');
    config.settings =
      {
        font = {
          normal.family = "FiraCode Nerd Font";
          size = 11;
        };
        window = {
          padding = {
            x = 10;
            y = 10;
          };
          opacity = 1.0;
        };
        scrolling.history = 10000;
        cursor.style.blinking = "Never";
        bell.duration = 0;
      }
      // lib.optionalAttrs (config.flavor != null) {
        general.import = ["${themes}/catppuccin-${config.flavor}.toml"];
      }
      // lib.optionalAttrs config.jay {
        terminal.osc52 = "OnlyCopy";
      };
  };

  flake.modules.user.alacritty = {
    config,
    helpers,
    lib,
    pkgs,
    ...
  }: let
    inherit (config.local) features;
    jay = config.local.alacritty.jayCompat;
    theme = config.local.catppuccin.alacritty;
    flavor =
      if helpers.featureEnabled "catppuccin" features && config.local.catppuccin.enable && theme.enable
      then theme.flavor
      else null;
  in {
    options.local.alacritty = {
      jayCompat = lib.mkOption {
        type = lib.types.bool;
        default = false;
        description = "Enable Jay compositor OSC 52 compatibility inside the Alacritty wrapper.";
      };
      package = lib.mkOption {
        type = lib.types.package;
        default =
          if jay && flavor == self.wrappers.alacritty.flavor
          then self.packages.${pkgs.stdenv.hostPlatform.system}.alacritty
          else self.wrappers.alacritty.wrap {inherit pkgs flavor jay;};
        description = "Alacritty used by the user profile and desktop launchers.";
      };
    };
    config = lib.mkIf features.alacritty.enable {
      home.packages = [config.local.alacritty.package];
    };
  };
}
