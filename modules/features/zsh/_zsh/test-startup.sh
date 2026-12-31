set -euo pipefail

unset ZDOTDIR __NIXFILES_PROFILE_LOADED
export HOME="$TMPDIR/home" TERM=xterm-256color
export XDG_CONFIG_HOME="$HOME/config" XDG_CACHE_HOME="$HOME/cache"
export XDG_DATA_HOME="$HOME/data" XDG_STATE_HOME="$HOME/state"
export XDG_RUNTIME_DIR="$HOME/runtime" XDG_CONFIG_DIRS="$HOME/config-dirs" XDG_DATA_DIRS="$HOME/data-dirs"
mkdir -p "$HOME/bin" "$HOME/profile/bin" "$HOME/profile/etc/xdg" "$HOME/profile/share" \
  "$XDG_CONFIG_HOME/zsh" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME"
mkdir -m 700 "$XDG_RUNTIME_DIR" "$XDG_CONFIG_DIRS" "$XDG_DATA_DIRS"
cd "$HOME"

"$NATIVE" -ic '(( ! $+functions[gcai] ))'
"$THEMED" -ic '
  [[ ! -w $ZDOTDIR && $HISTFILE == "$XDG_STATE_HOME/zsh/history" ]] &&
  [[ $HISTSIZE == 1000000 && $SAVEHIST == 1000000 ]] &&
  [[ -o sharehistory && -o histfcntllock && -o histignorespace ]] &&
  [[ $aliases[ll] == "eza -al --icons=always" && -z $aliases[nf] ]] &&
  [[ $ZSH_HIGHLIGHT_STYLES[command] == "fg=#a6e3a1" && -n $_comps[nix-build] ]] &&
  (( ${path[(Ie)$EZA_BIN]} && ${path[(Ie)$RIPGREP_BIN]} )) &&
  (( $+functions[_zsh_autosuggest_start] && $+functions[_zsh_highlight] )) &&
  ll >/dev/null && print proof | grep -q proof &&
  gcai --help
'
test -s "$XDG_CACHE_HOME/zsh/zcompdump"
env -u XDG_STATE_HOME "$PLAIN" -lic '
  [[ $HISTFILE == "$HOME/.local/state/zsh/history" &&
     $ZSH_HIGHLIGHT_STYLES[command] != "fg=#a6e3a1" ]]
'

ln -s "$REDIRECT" .zshenv
mkdir -p .config/zsh
cmp "$BOOTSTRAP" "$SESSION"
sed -e "s|/fixture/alice|$HOME|g" -e "s|/etc/profiles/per-user/alice|$HOME/profile|g" "$SESSION" > session
chmod 444 session
ln -s "$HOME/session" .config/zsh/session.zsh
ln -s "$HOME/session" "$XDG_CONFIG_HOME/zsh/session.zsh"
mkdir -p .zsh/plugins
ln -s "$PLUGIN" .zsh/plugins/proof
sed "s|/fixture/alice|$HOME|g" "$INTERACTIVE" > interactive
chmod 444 interactive
ln -s "$HOME/interactive" "$XDG_CONFIG_HOME/zsh/interactive.zsh"
chmod 555 "$XDG_CONFIG_HOME/zsh"
for shell in "$PLAIN" "$NATIVE"; do
  "$shell" -c '
    [[ $EDITOR == fixture-editor && $HISTFILE == "$HOME/bash-history" && $path[1] == "$HOME/custom bin" ]] &&
    [[ $path[2] == "$HOME/profile/bin" && $XDG_RUNTIME_DIR == "$HOME/runtime" ]] &&
    [[ $XDG_CONFIG_DIRS == "$HOME/profile/etc/xdg:$HOME/config-dirs" &&
       $XDG_DATA_DIRS == "$HOME/profile/share:$HOME/data-dirs" ]] &&
    [[ $FZF_CTRL_T_COMMAND == *"--exclude .git" && $FZF_ALT_C_OPTS == *"--tree"* ]] &&
    (( ! $+functions[gcai] ))
  '
  env -u XDG_CONFIG_HOME "$shell" -lc '[[ $EDITOR == fixture-editor && $XDG_CONFIG_HOME == "$HOME/config" && -o login ]]'
  env -u XDG_CONFIG_HOME -u XDG_STATE_HOME -u XDG_DATA_HOME "$shell" -lic '
    [[ $plugin_loaded == yes && $XDG_DATA_HOME == "$HOME/custom data" ]] &&
    [[ $HISTFILE == "$HOME/custom state/zsh/history" && $HISTSIZE == 1000000 && $SAVEHIST == 1000000 ]] &&
    [[ $aliases[v] == fixture-editor && $aliases[cd] == z && $aliases[yy] == yazi ]] &&
    (( $+functions[z] && $+functions[y] && $+functions[prompt_starship_precmd] && $+functions[_direnv_hook] )) &&
    (( ! $+functions[fzf-file-widget] ))
  '
done

export PATH="$HOME/bin:$PATH"
printf '#!%s\nprintf "%%s\\n" "$*" >> "$HOME/greetings"\n' "$SHELL" > bin/fastfetch
chmod +x bin/fastfetch
"$PLAIN" -ic true
test ! -e greetings
script -qec "$PLAIN -lic '(( \$+functions[fzf-file-widget] ))'" /dev/null
test "$(cat greetings)" = "--config examples/13"
