{
  inputs,
  self,
  ...
}: let
  defaultTheme = {flavour = "mocha";};
in {
  flake.wrappers.neovim = {
    config,
    lib,
    pkgs,
    wlib,
    ...
  }: let
    lazyvim = import ./_neovim/lazyvim.nix {
      inherit lib pkgs;
      inherit (inputs) lazyvim;
      inherit (config.settings) catppuccin extraPlugins;
    };
  in {
    imports = [wlib.wrapperModules.neovim];

    options.settings.extraPlugins = lib.mkOption {
      type = lib.types.listOf lib.types.attrs;
      default = [];
    };
    options.settings.catppuccin = lib.mkOption {
      type = lib.types.nullOr (lib.types.submodule {
        freeformType = (pkgs.formats.json {}).type;
        options.flavour = lib.mkOption {type = lib.types.str;};
      });
      default = defaultTheme;
    };

    config = {
      drv = {
        pname = "neovim";
        name = "neovim-${config.package.version}";
      };
      settings = {
        aliases = ["vi" "vim"];
        config_directory = lazyvim.configDir;
      };
      hosts.ruby.nvim-host.enable = false;
      runtimePkgs =
        [pkgs.nixd pkgs.alejandra pkgs.statix]
        ++ lib.optional (lib.meta.availableOn pkgs.stdenv.hostPlatform pkgs.wayland) pkgs.wl-clipboard
        ++ lazyvim.tools;
    };
  };

  flake.modules.user.neovim = {
    config,
    helpers,
    lib,
    pkgs,
    ...
  }: let
    theme =
      if helpers.featureEnabled "catppuccin" config.local.features && config.local.catppuccin.enable && config.local.catppuccin.nvim.enable
      then {flavour = config.local.catppuccin.nvim.flavor;} // config.local.catppuccin.nvim.settings
      else null;
    cfg = config.local.neovim;
    plugins = cfg.plugins;
    package =
      if theme == defaultTheme && plugins == [] && cfg.extraPackages == []
      then self.packages.${pkgs.stdenv.hostPlatform.system}.neovim
      else
        self.wrappers.neovim.wrap {
          inherit pkgs;
          settings.catppuccin = theme;
          runtimePkgs = cfg.extraPackages;
          settings.extraPlugins =
            map (entry: let
              inherit (entry) plugin;
            in
              {
                name = lib.getName plugin;
                dir = toString plugin;
                lazy = entry.optional;
              }
              // lib.optionalAttrs (entry.config != null) {
                config = lib.generators.mkLuaInline (
                  if entry.type == "lua"
                  then "function()\n${entry.config}\nend"
                  else "function() vim.cmd(${builtins.toJSON entry.config}) end"
                );
              })
            plugins;
        };
  in {
    options.local.neovim = {
      extraPackages = lib.mkOption {
        type = lib.types.listOf lib.types.package;
        default = [];
      };
      plugins = lib.mkOption {
        type = lib.types.listOf (lib.types.coercedTo lib.types.package (plugin: {inherit plugin;}) (lib.types.submodule {
          options = {
            plugin = lib.mkOption {type = lib.types.package;};
            optional = lib.mkOption {
              type = lib.types.bool;
              default = false;
            };
            config = lib.mkOption {
              type = lib.types.nullOr lib.types.lines;
              default = null;
            };
            type = lib.mkOption {
              type = lib.types.enum ["lua" "viml"];
              default = "viml";
            };
          };
        }));
        default = [];
      };
    };
    config = lib.mkIf config.local.features.neovim.enable {
      home.packages = [package];
      home.sessionVariables = {
        EDITOR = "nvim";
        VISUAL = "nvim";
        MANPAGER = lib.mkDefault "nvim +Man!";
      };
    };
  };

  perSystem = {
    config,
    pkgs,
    self',
    ...
  }: let
    adapterFixture = config.frameworkTesting.adapterFixture;
  in {
    checks.neovim = import ./_neovim/check.nix {
      inherit pkgs;
      inherit (self'.packages) neovim;
      inherit (adapterFixture) profileWith;
      wrapper = self.wrappers.neovim;
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.neovim = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "neovim" config (_: _: {
        directories = [".local/state/nvim"];
      });
    };
  };
}
