{
  inputs,
  self,
  ...
}: {
  perSystem = {
    pkgs,
    lib,
    ...
  }: {
    wrappers.packages.mako = !lib.meta.availableOn pkgs.stdenv.hostPlatform pkgs.mako;
  };

  flake.wrappers.mako = {
    config,
    lib,
    pkgs,
    wlib,
    ...
  }: let
    themes = inputs.catppuccin.packages.${pkgs.stdenv.hostPlatform.system}.mako;
    inherit (config) flavor accent;
  in {
    imports = [wlib.wrapperModules.mako];
    options = {
      flavor = lib.mkOption {
        type = lib.types.nullOr lib.types.str;
        default = "mocha";
      };
      accent = lib.mkOption {
        type = lib.types.str;
        default = "mauve";
      };
      jay = lib.mkOption {
        type = lib.types.bool;
        default = true;
      };
    };
    config = {
      wrapperImplementation = lib.mkDefault "binary";
      buildCommand.renameProvider = {
        after = ["symlinkScript"];
        data = ''
          mv "$out/share/dbus-1/services/"{fr.emersion.mako,org.freedesktop.Notifications}.service
        '';
      };
      settings =
        {
          anchor = "top-right";
          layer = "top";
          font = "FiraCode Nerd Font 11";
          width = 360;
          height = 120;
          margin = "12";
          padding = "8";
          border-size = 1;
          border-radius = 8;
          max-icon-size = 32;
          icons = true;
          markup = true;
          default-timeout = 5000;
          ignore-timeout = false;

          background-color = "#1e1e2eee";
          text-color = "#cdd6f4ff";
          border-color = "#89b4faff";
          progress-color = "over #313244ff";

          "mode=hyprland-gamemode".invisible = 1;
          "mode=hyprland-gaming-cli".invisible = 1;
          "urgency=low".default-timeout = 3000;
          "urgency=critical" = {
            default-timeout = 0;
            border-color = "#f38ba8ff";
          };
        }
        // lib.optionalAttrs (flavor != null) {
          include = "${themes}/catppuccin-${flavor}/catppuccin-${flavor}-${accent}";
        }
        // lib.optionalAttrs config.jay {
          "app-name=Jay".height = 360;
        };
    };
  };

  flake.modules.user.mako = {
    config,
    helpers,
    lib,
    pkgs,
    ...
  }: let
    inherit (config.local) features;
    jay = config.local.mako.jayCompat;
    theme =
      if helpers.featureEnabled "catppuccin" features && config.local.catppuccin.enable && config.local.catppuccin.mako.enable
      then config.local.catppuccin.mako
      else null;
    flavor = theme.flavor or null;
    accent = theme.accent or self.wrappers.mako.accent;
    mako =
      if jay && flavor == self.wrappers.mako.flavor && accent == self.wrappers.mako.accent
      then self.packages.${pkgs.stdenv.hostPlatform.system}.mako
      else
        self.wrappers.mako.wrap {
          inherit pkgs flavor accent jay;
        };
  in {
    options.local.mako.jayCompat = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = "Enable Jay compositor notification height rule inside the Mako wrapper.";
    };
    config = lib.mkIf features.mako.enable {
      home.packages = [mako];
      # Session-bus activation belongs to the account. The host filters
      # D-Bus directories out of the global profile link paths.
      xdg.dataFile."dbus-1/services/org.freedesktop.Notifications.service".source =
        "${mako}/share/dbus-1/services/org.freedesktop.Notifications.service";
    };
  };
}
