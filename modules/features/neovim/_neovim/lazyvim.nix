{
  pkgs,
  lib,
  lazyvim,
  catppuccin,
  extraPlugins,
}: let
  src = lazyvim + "/nix/lib";
  args = {inherit lib pkgs;};
  data = import (src + "/data-loading.nix") args;
  pluginArgs = args // {inherit (data) pluginMappings;};
  # Use GitHub archives for pinned, submodule-free trees. Keep the upstream NAR hash.
  resolver = import (src + "/plugin-resolution.nix") (pluginArgs
    // {
      pkgs =
        pkgs
        // {
          fetchgit = spec: let
            repo = builtins.match "https://github.com/([^/]+/[^/]+)" spec.url;
            original = pkgs.fetchgit spec;
          in
            if repo == null || (spec.fetchSubmodules or true)
            then original
            else
              pkgs.fetchzip {
                inherit (original) name;
                inherit (spec) sha256;
                url = "https://codeload.github.com/${builtins.head repo}/tar.gz/${spec.rev}";
                extension = "tar.gz";
              };
        };
    });
  dev = import (src + "/dev-path.nix") pluginArgs;
  treesitter = import (src + "/treesitter.nix") (args // {inherit (data) treesitterMappings extractLang;});
  dependencies = import (src + "/dependencies.nix") (args // {inherit (data) dependencies;});
  inherit (lazyvim.overlays.default pkgs pkgs) lazyvimOverrides;
  cfg = {
    enable = true;
    installCoreDependencies = true;
    pluginSource = "latest";
    treesitterParsers = [];
  };
  languages = with data.extrasMetadata.lang; [nix typescript];
  # Older installations default to plugins outside the package.
  defaults = {
    "coding.blink" = ''vim.g.lazyvim_cmp = "blink.cmp"'';
    "editor.snacks_explorer" = ''vim.g.lazyvim_explorer = "snacks"'';
    "editor.snacks_picker" = ''vim.g.lazyvim_picker = "snacks"'';
    "lang.typescript.vtsls" = ''vim.g.lazyvim_ts_lsp = "vtsls"'';
  };
  extras = map (extra: "${extra.category}.${extra.name}") languages ++ builtins.attrNames defaults;
  extraSources = map (extra: "extras.${extra}") extras;
  specs =
    builtins.filter (plugin: let
      sources = [plugin.source_file] ++ (plugin.extra_sources or []);
    in
      !(lazyvimOverrides ? ${plugin.repo})
      && ((plugin.is_core or false) || lib.intersectLists extraSources sources != []))
    data.pluginData.plugins;
  plugins = dev.createDevPath specs (map (resolver.resolvePlugin cfg) specs);
  pluginDir = name: "${plugins}/${dev.getLinkPath name}";

  parsers = treesitter.automaticTreesitterParsers cfg extras;
  # The manifest also lists query-only dependencies such as ecma and jsx.
  manifest = lib.importJSON (lazyvim + "/data/parser-manifest.json");
  queries = lib.unique (parsers ++ lib.concatMap (lang: manifest.parsers.${lang}.requires or []) parsers);
  site = pkgs.linkFarm "lazyvim-treesitter-site" (
    {parser = "${treesitter.treesitterGrammarsFromSource parsers}/parser";}
    // lib.genAttrs' queries (lang:
      lib.nameValuePair "queries/${lang}" "${pluginDir "nvim-treesitter/nvim-treesitter"}/runtime/queries/${lang}")
  );

  extraPluginSpecs =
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
    extraPlugins;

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
    ++ map (extra: {inherit (extra) import;}) languages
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
    ++ extraPluginSpecs
    ++ lib.optional (catppuccin != null) {
      plugin = "catppuccin/nvim";
      opts = catppuccin // {compile_path = lib.generators.mkLuaInline ''vim.fn.stdpath("cache") .. "/catppuccin-nvim"'';};
    }
  );
in {
  tools = dependencies.systemPackages cfg [];
  configDir = pkgs.linkFarm "lazyvim-config" {
    "init.lua" = pkgs.writeText "init.lua" ''
      vim.opt.rtp:prepend("${pluginDir "folke/lazy.nvim"}")
      ${builtins.readFile ./init.lua}
    '';
    "lua/config/options.lua" = pkgs.writeText "options.lua" (lib.concatLines (builtins.attrValues defaults));
    "lua/plugins.lua" = pkgs.writeText "plugins.lua" pluginSpecs;
  };
}
