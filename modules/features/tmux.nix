{self, ...}: let
  settings = {
    shortcut = "j";
    keyMode = "vi";
    mouse = true;
    focusEvents = true;
    historyLimit = 50000;
    escapeTime = 0;
    baseIndex = 1;
    clock24 = true;
    newSession = true;
    terminal = "tmux-256color";
    customPaneNavigationAndResize = true;
  };

  extraConfig = {
    configFile,
    lazygit,
  }: ''
    set -g detach-on-destroy off
    set -g status-position bottom
    set -g renumber-windows on
    set -g set-clipboard on
    bind c new-window -c "#{pane_current_path}"

    unbind '"'
    unbind %
    bind h split-window -h -c "#{pane_current_path}"
    bind v split-window -v -c "#{pane_current_path}"

    bind Enter split-window -v -c "#{pane_current_path}"

    bind-key C-a last-window
    bind-key r source-file ${configFile} \; display-message "tmux config reloaded"
    bind-key g new-window -n git -c "#{pane_current_path}" "${lazygit}"
    bind-key A command-prompt -p "session name" "new-session -A -s '%%'"

    bind-key -T copy-mode-vi v send-keys -X begin-selection
    bind-key -T copy-mode-vi y send-keys -X copy-selection-and-cancel
    bind-key -T copy-mode-vi Escape send-keys -X cancel
  '';
in {
  flake.wrappers.tmux = {
    wlib,
    config,
    lib,
    pkgs,
    ...
  }: {
    imports = [wlib.wrapperModules.tmux];
    inherit (settings) mouse historyLimit escapeTime baseIndex clock24 terminal;
    paneBaseIndex = settings.baseIndex;
    prefix = "C-${settings.shortcut}";
    modeKeys = settings.keyMode;
    statusKeys = settings.keyMode;
    configAfter = ''
      set -g focus-events ${
        if settings.focusEvents
        then "on"
        else "off"
      }
      ${lib.optionalString settings.customPaneNavigationAndResize ''
        bind j select-pane -D
        bind k select-pane -U
        bind l select-pane -R
        bind -r H resize-pane -L 5
        bind -r J resize-pane -D 5
        bind -r K resize-pane -U 5
        bind -r L resize-pane -R 5
      ''}
      ${extraConfig {
        configFile = lib.escapeShellArg config.constructFiles.generatedConfig.path;
        lazygit = lib.getExe pkgs.lazygit;
      }}
      ${lib.optionalString settings.newSession "new-session -A -s 0"}
    '';
  };
  perSystem = {pkgs, ...}: {packages.tmux-plain = pkgs.tmux;};
  flake.modules.user.tmux = {
    config,
    lib,
    pkgs,
    helpers,
    ...
  }: let
    cfg = config.local.tmux;
    theme = config.local.catppuccin.tmux;
    themed = helpers.featureEnabled "catppuccin" config.local.features && config.local.catppuccin.enable && theme.enable;
    package = self.wrappers.tmux.wrap {
      inherit pkgs;
      inherit (cfg) package;
      secureSocket = pkgs.stdenv.hostPlatform.isLinux;
      disableConfirmationPrompt = false;
      allowPassthrough = false;
      updateEnvironment = [];
      configAfter = lib.mkAfter cfg.extraConfig;
      plugins = lib.optional themed {
        plugin = (self.lib.catppuccinSources pkgs).tmux;
        configBefore = ''
          set -g @catppuccin_flavor '${theme.flavor}'
          ${theme.extraConfig}
        '';
      };
    };
  in {
    options.local.tmux = {
      package = lib.mkOption {
        type = lib.types.package;
        default = pkgs.tmux;
        description = "Tmux package to wrap for the user profile.";
      };
      extraConfig = lib.mkOption {
        type = lib.types.lines;
        default = "";
        description = "Tmux commands appended to the generated configuration.";
      };
    };
    config = lib.mkIf config.local.features.tmux.enable {
      home.packages = [package];
      local.zsh.shellAliases = lib.mkIf (helpers.featureEnabled "zsh" config.local.features) {
        ta = "tmux attach -t main";
        tn = "tmux new -As main";
        tls = "tmux ls";
      };
    };
  };
}
