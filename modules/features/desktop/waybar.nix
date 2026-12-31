{
  inputs,
  lib,
  self,
  ...
}: {
  flake.modules.user.waybar = {
    config,
    helpers,
    lib,
    osConfig,
    pkgs,
    ...
  }: let
    cfg = config.local.waybar;
    inherit (config.local) features;
    hyprland = helpers.featureEnabled "hyprland-core" features;
    lock = osConfig.programs.hyprlock.enable or false;
    power = helpers.featureEnabled "wlogout" features;
    catppuccin = config.local.catppuccin;
    theme = catppuccin.waybar or {};
    themed = helpers.featureEnabled "catppuccin" features && (catppuccin.enable or false) && (theme.enable or (catppuccin.autoEnable or catppuccin.enable or false));
    flavor = theme.flavor or (catppuccin.flavor or "mocha");
    accent = theme.accent or (catppuccin.accent or "mauve");
    styleFile = "${(self.lib.catppuccinSources pkgs).waybar}/${flavor}.css";
    separateTheme = (theme.mode or "prependImport") == "createLink";
    accentStyle = "@define-color accent @${accent};";
    json = pkgs.formats.json {};
    settings =
      if builtins.isAttrs cfg.settings
      then lib.attrValues cfg.settings
      else cfg.settings;
    waybar = inputs.wrappers.wrappers.waybar.apply {
      inherit pkgs;
      inherit (cfg) package;
      configFile.content = builtins.toJSON (map (lib.filterAttrs (_: value: value != null)) settings);
      "style.css".content = cfg.style;
    };
  in {
    options.local.waybar = {
      package = lib.mkPackageOption pkgs "waybar" {};
      settings = lib.mkOption {
        type = lib.types.either (lib.types.listOf json.type) (lib.types.attrsOf json.type);
        default = [];
      };
      style = lib.mkOption {
        type = lib.types.nullOr (lib.types.either lib.types.path lib.types.lines);
        default = null;
      };
    };

    config = lib.mkIf features.waybar.enable {
      home.packages = [waybar.package];
      xdg.configFile = {
        "waybar/config" = lib.mkIf (settings != []) {text = waybar.configFile.content;};
        "waybar/style.css" = lib.mkIf (cfg.style != null) (
          if builtins.isPath cfg.style || lib.isStorePath cfg.style
          then {source = cfg.style;}
          else {text = waybar."style.css".content;}
        );
        "waybar/catppuccin.css" = lib.mkIf (themed && separateTheme) {
          source = pkgs.runCommandLocal "waybar-catppuccin.css" {} ''
            cat ${lib.escapeShellArg styleFile} > "$out"
            printf '\n%s\n' ${lib.escapeShellArg accentStyle} >> "$out"
          '';
        };
      };
      local.waybar = {
        settings.main =
          {
            layer = "top";
            position = "top";
            height = 28;
            spacing = 8;

            modules-left = lib.optional hyprland "hyprland/workspaces";
            modules-center = [];
            modules-right =
              [
                "pulseaudio"
                "backlight"
                "battery"
                "clock"
                "tray"
              ]
              ++ lib.optional lock "custom/lock" ++ lib.optional power "custom/power";
          }
          // lib.optionalAttrs hyprland {
            "hyprland/workspaces" = {
              on-scroll-up = "hyprctl dispatch workspace e-1";
              on-scroll-down = "hyprctl dispatch workspace e+1";
              on-click = "activate";
              active-only = false;
              all-outputs = true;
              format = "{}";
              persistent-workspaces = {
                "*" = 5;
              };
            };
          }
          // {
            pulseaudio = {
              format = "{icon} {volume}%";
              format-muted = "";
              format-icons.default = ["" "" ""];
              on-click = "pavucontrol";
            };

            backlight = {
              format = "{icon}";
              format-icons = ["" "" "" "" "" "" "" "" ""];
            };

            battery = {
              states = {
                warning = 30;
                critical = 15;
              };
              format = "{icon} {capacity}%";
              format-charging = " {capacity}%";
              format-plugged = " {capacity}%";
              format-alt = "{icon} {capacity}%";
              format-icons = ["" "" "" "" "" "" "" "" "" "" "" ""];
            };

            clock = {
              format = "{:%H:%M}";
              tooltip-format = "<big>{:%Y %B}</big>\n<tt><small>{calendar}</small></tt>";
            };

            tray = {
              icon-size = 18;
              spacing = 8;
            };
          }
          // lib.optionalAttrs lock {
            "custom/lock" = {
              tooltip = false;
              on-click = "hyprlock &";
              format = "";
            };
          }
          // lib.optionalAttrs power {
            "custom/power" = {
              tooltip = false;
              on-click = "wlogout &";
              format = "";
            };
          };

        style = lib.mkMerge [
          (lib.mkIf (themed && !separateTheme) (lib.mkBefore ''
            @import "${styleFile}";
            ${accentStyle}
          ''))
          ''
            * {
              font-family: FantasqueSansMono Nerd Font;
              font-size: 15px;
              min-height: 0;
              border: none;
              box-shadow: none;
              text-shadow: none;
            }

            #waybar {
              background: transparent;
              color: @text;
            }

            #workspaces,
            #tray,
            #backlight,
            #clock,
            #battery,
            #pulseaudio,
            #custom-lock,
            #custom-power {
              background-color: @surface0;
              padding: 0.25rem 0.65rem;
              margin: 3px 0;
            }

            #workspaces {
              border-radius: 0.7rem;
              margin-left: 0.6rem;
            }

            #workspaces button {
              color: @lavender;
              border-radius: 0.55rem;
              padding: 0 0.45rem;
            }

            #workspaces button.active {
              color: @sky;
            }

            #pulseaudio {
              color: @maroon;
              border-radius: 0.7rem 0 0 0.7rem;
              margin-left: 0.6rem;
            }

            #backlight { color: @yellow; }
            #battery { color: @green; }
            #battery.warning:not(.charging) { color: @red; }
            #clock { color: @blue; }
            #tray { border-radius: 0 0.7rem 0.7rem 0; }
            #custom-lock { color: @lavender; border-radius: 0.7rem 0 0 0.7rem; }
            #custom-power { color: @red; border-radius: 0 0.7rem 0.7rem 0; margin-right: 0.6rem; }
          ''
        ];
      };
    };
  };

  perSystem = {
    desktopFixture,
    homeWith,
    ...
  }: let
    inherit (desktopFixture) host user;
  in {
    frameworkSuites.configurations = {
      testWaybarDoesNotAdvertiseDisabledProviders = {
        expr = let
          profile =
            homeWith host user {local.features.waybar.enable = lib.mkForce true;};
          files = profile.xdg.configFile;
          bar = builtins.head (builtins.fromJSON files."waybar/config".text);
        in {
          workspaces = bar.modules-left;
          hasWorkspaceConfig = bar ? "hyprland/workspaces";
          hasLock = lib.elem "custom/lock" bar.modules-right;
          hasPower = lib.elem "custom/power" bar.modules-right;
          backlight = bar.backlight.device;
          managesConfig = files."waybar/config".enable;
          managesStyle = files."waybar/style.css".enable;
        };
        expected = {
          workspaces = [];
          hasWorkspaceConfig = false;
          hasLock = false;
          hasPower = true;
          backlight = "intel_backlight";
          managesConfig = false;
          managesStyle = false;
        };
      };
    };
  };
}
