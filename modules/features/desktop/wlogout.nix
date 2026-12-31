{self, ...}: {
  flake.modules.user.wlogout = {
    config,
    helpers,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.local.wlogout;
    inherit (config.local) features;
    catppuccin = config.local.catppuccin;
    theme = catppuccin.wlogout or {};
    themed = helpers.featureEnabled "catppuccin" features && (catppuccin.enable or false) && (theme.enable or (catppuccin.autoEnable or catppuccin.enable or false));
    flavor = theme.flavor or (catppuccin.flavor or "mocha");
    accent = theme.accent or (catppuccin.accent or "mauve");
    iconStyle = theme.iconStyle or "wlogout";
    source = (self.lib.catppuccinSources pkgs).wlogout;
    json = pkgs.formats.json {};
  in {
    options.local.wlogout = {
      package = lib.mkPackageOption pkgs "wlogout" {nullable = true;};
      layout = lib.mkOption {
        type = lib.types.listOf json.type;
        default = [];
      };
      style = lib.mkOption {
        type = lib.types.nullOr (lib.types.either lib.types.path lib.types.lines);
        default = null;
      };
    };

    config = lib.mkIf features.wlogout.enable {
      home.packages = lib.optional (cfg.package != null) cfg.package;
      xdg.configFile = {
        "wlogout/layout" = lib.mkIf (cfg.layout != []) {
          text = lib.concatMapStrings (item: builtins.toJSON (lib.filterAttrs (_: value: value != null) item) + "\n") cfg.layout;
        };
        "wlogout/style.css" = lib.mkIf (cfg.style != null) (
          if builtins.isPath cfg.style || lib.isStorePath cfg.style
          then {source = cfg.style;}
          else {text = cfg.style;}
        );
      };
      local.wlogout = {
        style = lib.mkIf themed (lib.concatStrings [
          ''
            @import url("${source}/themes/${flavor}/${accent}.css");
          ''
          (lib.concatMapStrings (icon: ''
            #${icon} {
              background-image: url("${source}/icons/${iconStyle}/${flavor}/${accent}/${icon}.svg");
            }
          '') ["hibernate" "lock" "logout" "reboot" "shutdown" "suspend"])
          (theme.extraStyle or "")
        ]);
        layout = [
          {
            label = "lock";
            text = "Lock";
            keybind = "l";
            action = "sleep 1; hyprlock";
          }
          {
            label = "hibernate";
            text = "Hibernate";
            keybind = "h";
            action = "sleep 1; systemctl hibernate";
          }
          {
            label = "logout";
            text = "Exit";
            keybind = "e";
            action = "sleep 1; loginctl terminate-user $USER";
          }
          {
            label = "shutdown";
            text = "Shutdown";
            keybind = "s";
            action = "sleep 1; systemctl poweroff";
          }
          {
            label = "suspend";
            text = "Suspend";
            keybind = "u";
            action = "sleep 1; systemctl suspend";
          }
          {
            label = "reboot";
            text = "Reboot";
            keybind = "r";
            action = "sleep 1; systemctl reboot";
          }
        ];
      };
    };
  };
}
