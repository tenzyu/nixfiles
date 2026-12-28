{
  history,
  themed,
  self,
}: {
  config,
  wlib,
  lib,
  pkgs,
  ...
}: let
  theme = lib.optionalString themed ''
    source ${(self.lib.catppuccinSources pkgs).zsh-syntax-highlighting}/catppuccin_mocha-zsh-syntax-highlighting.zsh
  '';
  session = ''
    if [[ -r "''${XDG_CONFIG_HOME:-$HOME/.config}/zsh/session.zsh" ]]; then
      source "''${XDG_CONFIG_HOME:-$HOME/.config}/zsh/session.zsh"
    fi

    if [[ -o interactive ]]; then
      typeset -U path cdpath fpath manpath
      fpath+=(${pkgs.nix-zsh-completions}/share/zsh/site-functions)
      _zsh_cache="''${XDG_CACHE_HOME:-$HOME/.cache}/zsh"
      ${pkgs.coreutils}/bin/mkdir -p -- "$_zsh_cache"
      # NixOS calls compinit in /etc/zshrc before our read-only .zshrc.
      alias compinit='compinit -d "$_zsh_cache/zcompdump"'
    fi
  '';
in {
  imports = [wlib.wrapperModules.zsh];
  hmSessionVariables = null;

  zshenv.content = ''
    if [[ ! -o login ]]; then
      ${session}
    fi
  '';
  constructFiles.zprofile = {
    relPath = "${config.zdotFilesDirname}/.zprofile";
    output = config.zdotFilesOutput;
    content = session;
  };

  zshAliases = {
    c = "clear";
    q = "exit";
    shutdown = "systemctl poweroff";
    update-grub = "sudo grub-mkconfig -o /boot/grub/grub.cfg";
    ls = "eza --color=always --long --git --no-filesize --icons=always --no-time --no-user --no-permissions";
    ll = "eza -al --icons=always";
    lt = "eza -a --tree --level=3 --icons=always";
    zed = "zeditor";
    wget = ''wget --hsts-file="''${XDG_DATA_HOME:-$HOME/.local/share}/wget-hsts"'';
    grep = "rg";
    moe = "moree";
    fk = "thefuck";
    tk = "thefuck";
  };

  zshrc.content = ''
    if (( ! $+functions[compdef] )); then
      autoload -Uz compinit && compinit
    fi
    unalias compinit
    unset _zsh_cache
    [[ -t 0 ]] || unsetopt zle

    source ${pkgs.zsh-autosuggestions}/share/zsh-autosuggestions/zsh-autosuggestions.zsh
    source ${./zshrc/20-terminal-first.zsh}

    if [[ -r "''${XDG_CONFIG_HOME:-$HOME/.config}/zsh/interactive.zsh" ]]; then
      source "''${XDG_CONFIG_HOME:-$HOME/.config}/zsh/interactive.zsh"
    else
      path+=(${pkgs.eza}/bin ${pkgs.ripgrep}/bin)
      HISTSIZE=${toString history.size}
      SAVEHIST=$HISTSIZE
      HISTFILE="${history.path}"
      ${pkgs.coreutils}/bin/mkdir -p -- "''${HISTFILE:h}"
      setopt HIST_FCNTL_LOCK HIST_IGNORE_DUPS HIST_IGNORE_SPACE SHARE_HISTORY NO_APPEND_HISTORY
      ${theme}
    fi
    typeset +x HISTFILE

    if [[ -t 1 && $(tty) == *"pts"* ]] && (( $+commands[fastfetch] )); then
      fastfetch --config examples/13
    fi

    source ${pkgs.zsh-syntax-highlighting}/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
    ZSH_HIGHLIGHT_HIGHLIGHTERS=(main)
  '';
}
