{
  pkgs,
  lib,
  lazyvim,
  catppuccin,
}: let
  src = lazyvim + "/nix/lib";
  data = import (src + "/data-loading.nix") {inherit lib pkgs;};
  resolver = import (src + "/plugin-resolution.nix") {
    inherit lib pkgs;
    inherit (data) pluginMappings;
  };
  dev = import (src + "/dev-path.nix") {
    inherit lib pkgs;
    inherit (data) pluginMappings;
  };
  treesitter = import (src + "/treesitter.nix") {
    inherit lib pkgs;
    inherit (data) treesitterMappings extractLang;
  };
  inherit (lazyvim.overlays.default pkgs pkgs) lazyvimOverrides;
  languages = ["lang.nix" "lang.typescript"];
  defaults = {
    cmp = {
      extra = "coding.blink";
      value = "blink.cmp";
    };
    picker = {
      extra = "editor.snacks_picker";
      value = "snacks";
    };
    explorer = {
      extra = "editor.snacks_explorer";
      value = "snacks";
    };
    ts_lsp = {
      extra = "lang.typescript.vtsls";
      value = "vtsls";
    };
  };
  extras = languages ++ lib.mapAttrsToList (_: v: v.extra) defaults;
  enabled = plugin:
    (plugin.is_core or false)
    || lib.any (extra: builtins.elem "extras.${extra}" ([plugin.source_file] ++ (plugin.extra_sources or []))) extras;
  specs = builtins.filter (p: enabled p && !(lazyvimOverrides ? ${p.repo})) data.pluginData.plugins;
  plugins = dev.createDevPath specs (map (resolver.resolvePlugin {pluginSource = "latest";}) specs);
  pluginDir = name: "${plugins}/${dev.getLinkPath name}";

  parsers = treesitter.treesitterGrammarsFromSource (treesitter.automaticTreesitterParsers {
      enable = true;
      treesitterParsers = [];
    }
    extras);
  # Include inherited query sets (e.g. ecma for TypeScript) without advertising uninstalled parsers.
  site = pkgs.runCommand "lazyvim-treesitter-site" {} ''
    mkdir -p "$out/queries"
    ln -s ${parsers}/parser "$out/parser"
    queries=${pluginDir "nvim-treesitter/nvim-treesitter"}/runtime/queries
    link_queries() {
      local lang=$1 base
      if [[ -d "$queries/$lang" && ! -e "$out/queries/$lang" ]]; then
        ln -s "$queries/$lang" "$out/queries/$lang"
        for base in $(sed -n 's/^; inherits: *//p' "$queries/$lang"/*.scm | tr ',()' ' '); do
          link_queries "$base"
        done
      fi
    }
    for file in "$out/parser"/*.so; do
      link_queries "$(basename "$file" .so)"
    done
  '';

  pluginSpecs = lazyvim.lib.lazyConfig (
    [
      {
        plugin = "LazyVim/LazyVim";
        dir = pluginDir "LazyVim/LazyVim";
        import = "lazyvim.plugins";
        # The bare name can resolve to Neovim's built-in colorscheme before the plugin loads.
        opts = lib.optionalAttrs (catppuccin != null) {colorscheme = "catppuccin-${catppuccin.flavour}";};
      }
    ]
    ++ map (name: {import = "lazyvim.plugins.extras.${name}";}) languages
    ++ lib.mapAttrsToList (name: opts: {plugin = name;} // opts) lazyvimOverrides
    ++ map (p: {
      plugin = p.name;
      dir = pluginDir p.name;
      optional = true;
      pin = true;
    })
    specs
    ++ [
      {
        plugin = "neovim/nvim-lspconfig";
        opts.servers = {
          nil_ls = false;
          nixd = true;
        };
      }
      {
        plugin = "stevearc/conform.nvim";
        opts.formatters_by_ft.nix = ["alejandra"];
      }
      {
        plugin = "nvim-treesitter/nvim-treesitter";
        build = false;
        opts = lib.generators.mkLuaInline ''
          function(_, opts)
            opts.install_dir = "${site}"
            opts.ensure_installed = {}
          end
        '';
      }
    ]
    ++ lib.optional (catppuccin != null) {
      plugin = "catppuccin/nvim";
      opts = catppuccin // {compile_path = lib.generators.mkLuaInline ''vim.fn.stdpath("cache") .. "/catppuccin-nvim"'';};
    }
  );
in {
  tools = lib.unique (map (tool: pkgs.${tool.nixpkg}) data.dependencies.core);
  configDir = pkgs.linkFarm "lazyvim-config" {
    "init.lua" = pkgs.writeText "init.lua" ''
      vim.opt.rtp:prepend("${pluginDir "folke/lazy.nvim"}")
      local defaults = ${lib.generators.toLua {} (lib.mapAttrs (_: v: v.value) defaults)}
      ${builtins.readFile ./init.lua}
    '';
    "lua/plugins.lua" = pkgs.writeText "plugins.lua" pluginSpecs;
  };
}
