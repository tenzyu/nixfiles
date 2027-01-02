# Native Rofi modes handle application and PATH launches.
launch_terminal() {
  exec "${scope_prefix[@]}" "$terminal" "$@"
}
actions=()
case "${1:-}" in
  custom)
    [[ -n $terminal ]] || exit 0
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
    actions+=('Jay control center')
    if [[ -n ${NIXFILES_JAY_CONFIG_DIR:-} ]]; then actions+=('Open Jay config directory'); fi
    if ((${#scope_prefix[@]})); then actions+=('Application CPU weight'); fi
    if [[ -n $ime_remote ]]; then actions+=('Toggle input method'); fi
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
    'Open Jay config directory') exec jay --config-dir "$NIXFILES_JAY_CONFIG_DIR" config open-dir ;;
    'Toggle input method') exec "$ime_remote" -t ;;
    'Application CPU weight') exec app-cpu-weight ;;
  esac
done
