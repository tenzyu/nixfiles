{
  pkgs,
  wrapper,
  profileWith,
  neovim,
}: let
  themed = {
    local.features.neovim.enable = true;
    local.features.catppuccin.enable = true;
  };
  account = profileWith (pkgs.lib.recursiveUpdate themed {
    local.neovim = {
      extraPackages = [pkgs.hello];
      plugins = [pkgs.vimPlugins.vim-surround];
    };
  });
  custom =
    pkgs.lib.findSingle
    (p: pkgs.lib.getName p == "neovim")
    (throw "Custom profile is missing Neovim")
    (throw "Custom profile has multiple Neovim packages")
    account.home.packages;
  variant = catppuccin:
    wrapper.wrap {
      inherit pkgs;
      settings = {inherit catppuccin;};
    };
in
  assert builtins.elem neovim (profileWith themed).home.packages;
    pkgs.runCommand "check-neovim" {} ''
      run_editor() {
        local root="$PWD/$1"
        mkdir -p "$root/home"
        env -i HOME="$root/home" PATH=/nonexistent EXPECTED_THEME="$1" \
          XDG_CONFIG_HOME="$root/config" XDG_CACHE_HOME="$root/cache" \
          XDG_DATA_HOME="$root/data" XDG_STATE_HOME="$root/state" \
          "$2" --headless "''${@:3}" +cquit
      }
      check_editor() {
        local root="$PWD/$1"
        run_editor "$@" "+luafile ${./check.lua}"
        test ! -e "$root/config/nvim"
        for path in pack/hm parser queries; do
          test ! -e "$root/data/nvim/site/$path"
        done
        if [[ $1 != unconfigured ]]; then
          test -s "$root/state/nvim/shada/main.shada"
          test -s "$root/state/nvim/lazyvim.json"
        fi
        if [[ $1 == catppuccin-* ]]; then
          test -s "$root/cache/nvim/catppuccin-nvim/cached"
        fi
      }
      check_editor unconfigured ${pkgs.neovim-unwrapped}/bin/nvim
      check_editor catppuccin-mocha ${neovim}/bin/nvim
      check_editor tokyonight-moon ${variant null}/bin/vi
      check_editor catppuccin-latte ${variant {flavour = "latte";}}/bin/vim

      run_editor custom ${custom}/bin/nvim "+lua
        assert(vim.fn.executable('hello') == 1)
        assert(vim.g.loaded_surround == 1)
        vim.cmd.quitall()"

      mkdir -p legacy/config/nvim
      echo '{"version":7,"news":{"user":"saved"},"extras":["lazyvim.plugins.extras.editor.fzf"]}' > original.json
      install -m444 original.json legacy.json
      ln -s "$PWD/legacy.json" legacy/config/nvim/lazyvim.json
      for value in saved updated; do
        run_editor legacy ${neovim}/bin/nvim "+lua
          local json = LazyVim.config.json
          assert(json.path == vim.fn.stdpath('state') .. '/lazyvim.json', json.path)
          assert(json.data.version == json.version and json.data.news.user == '$value', 'lost state')
          assert(vim.tbl_contains(json.data.extras, 'lazyvim.plugins.extras.editor.fzf'))
          assert(LazyVim.config.get_default('picker').name == 'snacks')
          json.data.news.user = 'updated'
          LazyVim.json.save()
          vim.cmd.quitall()"
        test -L legacy/config/nvim/lazyvim.json
        cmp original.json legacy.json
      done

      echo 'let x=1;in {x=x;}' > fixture.nix
      run_editor nix ${neovim}/bin/nvim fixture.nix "+luafile ${./check-nix.lua}"
      touch "$out"
    ''
