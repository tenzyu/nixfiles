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
        configFile = lib.escapeShellArg "#{config_files}";
        lazygit = lib.getExe pkgs.lazygit;
      }}
      ${lib.optionalString settings.newSession "new-session -A -s 0"}
    '';
  };
  perSystem = {pkgs, ...}: {packages.tmux-plain = pkgs.tmux;};
  flake.modules.homeManager.tmux = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.tmux.enable {
      programs.tmux =
        settings
        // {
          enable = true;
          extraConfig = extraConfig {
            configFile = "~/.config/tmux/tmux.conf";
            lazygit = "lazygit";
          };
          package = lib.mkDefault self.packages.${pkgs.stdenv.hostPlatform.system}.tmux-plain;
        };
    };
  };
}
