{inputs, ...}: let
  assets = ./_catppuccin;
  lockedSource = {
    catppuccin = inputs.catppuccin.narHash;
    nixpkgs = inputs.catppuccin.inputs.nixpkgs.narHash;
  };
  sources = pkgs:
    assert pkgs.lib.assertMsg
    (builtins.fromJSON (builtins.readFile (assets + "/source.json")) == lockedSource)
    "Catppuccin assets are stale: run bash modules/features/desktop/_catppuccin/refresh.sh and stage modules/features/desktop/_catppuccin with flake.lock.";
      inputs.catppuccin.packages.${pkgs.stdenv.hostPlatform.system}
      // {
        firefox = assets + "/firefox";
        starship = assets + "/starship";
        palette = assets + "/palette";
      };
in {
  flake.lib.catppuccinSources = sources;

  flake.modules.nixos.catppuccin = {
    config,
    lib,
    pkgs,
    ...
  }: {
    imports = [
      inputs.catppuccin.nixosModules.catppuccin
    ];

    config = lib.mkIf config.local.features.catppuccin.enable {
      catppuccin = {
        enable = true;
        autoEnable = true;
        cache.enable = true;
        sources = sources pkgs;
      };
    };
  };

  flake.modules.user.catppuccin = {
    config,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.local.catppuccin;
    colors = ["rosewater" "flamingo" "pink" "mauve" "red" "maroon" "peach" "yellow" "green" "teal" "sky" "sapphire" "blue" "lavender"];
    flavors = ["latte" "frappe" "macchiato" "mocha"];
    palette = flavor: accent: {
      flavor = lib.mkOption {
        type = lib.types.enum flavors;
        default = flavor;
      };
      accent = lib.mkOption {
        type = lib.types.enum colors;
        default = accent;
      };
    };
    app =
      {
        enable = lib.mkOption {
          type = lib.types.bool;
          default = cfg.autoEnable;
        };
      }
      // palette cfg.flavor cfg.accent;
    applications = [
      "alacritty"
      "btop"
      "delta"
      "foliate"
      "glamour"
      "hyprland"
      "kitty"
      "mako"
      "rofi"
      "starship"
      "tmux"
      "yazi"
      "zsh-syntax-highlighting"
    ];
    foliateTheme = "catppuccin-${cfg.foliate.flavor}.json";
  in {
    options.local.catppuccin =
      palette "mocha" "mauve"
      // lib.genAttrs applications (_: app)
      // {
        enable = lib.mkEnableOption "Catppuccin for the user profile";
        autoEnable = lib.mkOption {
          type = lib.types.bool;
          default = cfg.enable;
        };
        nvim =
          app
          // {
            settings = lib.mkOption {
              type = lib.types.attrsOf (pkgs.formats.json {}).type;
              default = {};
            };
          };
        waybar =
          app
          // {
            mode = lib.mkOption {
              type = lib.types.enum ["prependImport" "createLink"];
              default = "prependImport";
            };
          };
        wlogout =
          app
          // {
            iconStyle = lib.mkOption {
              type = lib.types.enum ["wlogout" "wleave"];
              default = "wlogout";
            };
          };
        zed =
          app
          // {
            italics = lib.mkOption {
              type = lib.types.bool;
              default = true;
            };
            icons = app;
          };
        firefox =
          app
          // {
            profiles.default =
              palette cfg.firefox.flavor cfg.firefox.accent
              // {
                enable = lib.mkOption {
                  type = lib.types.bool;
                  default = cfg.firefox.enable;
                };
              };
          };
      };

    config = lib.mkMerge [
      {local.catppuccin.enable = lib.mkDefault config.local.features.catppuccin.enable;}
      (lib.mkIf (cfg.enable && cfg.glamour.enable) {
        home.sessionVariables.GLAMOUR_STYLE = "${(sources pkgs).glamour}/catppuccin-${cfg.glamour.flavor}.json";
      })
      (lib.mkIf (cfg.enable && cfg.foliate.enable) {
        xdg.configFile."com.github.johnfactotum.Foliate/themes/${foliateTheme}".source =
          "${(sources pkgs).foliate}/${foliateTheme}";
      })
    ];
  };
}
