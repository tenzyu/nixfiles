# Native Rofi modes handle application and PATH launches.
launch_terminal() {
  if [[ -n ${NIXFILES_APP2UNIT:-} ]]; then
    exec "$NIXFILES_APP2UNIT" -t scope -s app.slice -C -- alacritty "$@"
  fi
  exec alacritty "$@"
}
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
    if [[ -n ${NIXFILES_APP2UNIT:-} ]]; then actions+=('Application CPU weight'); fi
    if command -v fcitx5-remote >/dev/null; then actions+=('Toggle input method'); fi
    ;;
  *) exit 2 ;;
esac
((${#actions[@]})) || exit 0
selection="$(printf '%s\n' "${actions[@]}" | rofi -dmenu -replace -i -no-custom -format s -p "$prompt")" || exit 0
for action in "${actions[@]}"; do
  [[ $selection == "$action" ]] || continue
  case "$action" in
    'Nixfiles shell') launch_terminal --working-directory "$NIXFILES_FLAKE_PATH" ;;
    'Nixfiles GitUI') launch_terminal --working-directory "$NIXFILES_FLAKE_PATH" -e gitui ;;
    'System monitor') launch_terminal -e btop ;;
    'Disk usage') launch_terminal -e dua i ;;
    'Jay control center') exec jay control-center ;;
    'Open Jay config directory') exec jay config open-dir ;;
    'Toggle input method') exec fcitx5-remote -t ;;
    'Application CPU weight') exec app-cpu-weight ;;
  esac
done
