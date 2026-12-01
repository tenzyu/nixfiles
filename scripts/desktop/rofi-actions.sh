# Native Rofi modes handle application and PATH launches.
actions=()
case "${1:-}" in
  custom)
    prompt=Commands
    if [[ -n ${NIXFILES_FLAKE_PATH:-} && -d $NIXFILES_FLAKE_PATH ]]; then
      actions+=('Nixfiles shell')
      if command -v gitui >/dev/null; then actions+=('Nixfiles GitUI'); fi
    fi
    if command -v btop >/dev/null; then actions+=('System monitor'); fi
    if command -v dua >/dev/null; then actions+=('Disk usage'); fi
    ;;
  desktop)
    prompt=Desktop
    actions+=('Jay control center' 'Open Jay config directory')
    if command -v fcitx5-remote >/dev/null; then actions+=('Toggle input method'); fi
    ;;
  *) exit 2 ;;
esac
((${#actions[@]})) || exit 0
selection="$(printf '%s\n' "${actions[@]}" | rofi -dmenu -replace -i -no-custom -format s -p "$prompt")" || exit 0
for action in "${actions[@]}"; do
  [[ $selection == "$action" ]] || continue
  case "$action" in
    'Nixfiles shell') exec alacritty --working-directory "$NIXFILES_FLAKE_PATH" ;;
    'Nixfiles GitUI') exec alacritty --working-directory "$NIXFILES_FLAKE_PATH" -e gitui ;;
    'System monitor') exec alacritty -e btop ;;
    'Disk usage') exec alacritty -e dua i ;;
    'Jay control center') exec jay control-center ;;
    'Open Jay config directory') exec jay config open-dir ;;
    'Toggle input method') exec fcitx5-remote -t ;;
  esac
done
