{self, ...}: {
  flake.wrappers.kitty = {wlib, ...}: {
    imports = [wlib.wrapperModules.kitty];

    settings = {
      font_family = "FiraCode Nerd Font";
      font_size = 11;
      bold_font = "auto";
      italic_font = "auto";
      bold_italic_font = "auto";
      remember_window_size = "no";
      initial_window_width = 950;
      initial_window_height = 500;
      cursor_blink_interval = 0;
      scrollback_lines = 10000;
      scrollbar = "never";
      scrollbar_interactive = "no";
      wheel_scroll_min_lines = 1;
      enable_audio_bell = "no";
      window_padding_width = 10;
      hide_window_decorations = "yes";
      background_opacity = "1.0";
      dynamic_background_opacity = "no";
      confirm_os_window_close = 0;
      selection_foreground = "none";
      selection_background = "none";
    };

    keybindings = {
      "ctrl+shift+f12" = "clear_terminal reset active";
      "ctrl+shift+h" = "show_scrollback";
    };
  };

  flake.modules.user.kitty = {
    config,
    helpers,
    lib,
    pkgs,
    ...
  }: let
    inherit (config.local) features;
    theme = config.local.catppuccin.kitty;
    themed = helpers.featureEnabled "catppuccin" features && config.local.catppuccin.enable && theme.enable;
    zsh = helpers.featureEnabled "zsh" features;
    kitty = self.wrappers.kitty.apply ({
        inherit pkgs;
        themeFile =
          if themed
          then "Catppuccin-${lib.toSentenceCase theme.flavor}"
          else null;
      }
      // lib.optionalAttrs zsh {settings.shell_integration = "no-rc";});
  in {
    config = lib.mkIf config.local.features.kitty.enable {
      home.packages = [kitty.package];
      xdg.configFile."kitty/kitty.conf".text = kitty.constructFiles.kittyConfig.content;
      local.zsh.initContent = lib.mkIf zsh (lib.mkOrder 1000 ''
        if [[ -n "''${KITTY_INSTALLATION_DIR-}" ]]; then
          export KITTY_SHELL_INTEGRATION=no-rc
          autoload -Uz -- "$KITTY_INSTALLATION_DIR"/shell-integration/zsh/kitty-integration
          kitty-integration
          unfunction kitty-integration
        fi
      '');
    };
  };
}
