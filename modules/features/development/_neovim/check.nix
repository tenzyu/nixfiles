{
  pkgs,
  wrapper,
  neovim,
}: let
  variant = catppuccin:
    wrapper.wrap {
      inherit pkgs;
      settings = {inherit catppuccin;};
    };
in
  pkgs.runCommand "check-neovim" {} ''
    check_editor() {
      local root="$PWD/$1"
      mkdir -p "$root/home"
      env -i HOME="$root/home" PATH=/nonexistent EXPECTED_THEME="$1" \
        XDG_CONFIG_HOME="$root/config" XDG_CACHE_HOME="$root/cache" \
        XDG_DATA_HOME="$root/data" XDG_STATE_HOME="$root/state" \
        "$2" --headless "+luafile ${./check.lua}" +cquit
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
    touch "$out"
  ''
