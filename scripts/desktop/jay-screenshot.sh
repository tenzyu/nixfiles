# Do not replace the selection until the capture has completed successfully.
set -euo pipefail
mode="${1:-}"
[[ "$mode" == area || "$mode" == full ]] || exit 64
umask 077
stage="$(mktemp "${XDG_RUNTIME_DIR:?}/jay-screenshot.XXXXXX")"
trap 'rm -f -- "$stage"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
case "$mode" in
  area)
    # Freeze before slurp changes focus. Expand variables in still's child shell.
    # shellcheck disable=SC2016
    JAY_SCREENSHOT_STAGE="$stage" still -c '
      geometry="$(slurp)" || exit 0
      [ -n "$geometry" ] || exit 0
      grim -g "$geometry" - > "$JAY_SCREENSHOT_STAGE" && [ -s "$JAY_SCREENSHOT_STAGE" ]
    '
    [[ -s "$stage" ]] || exit 0
    ;;
  full)
    grim - > "$stage"
    [[ -s "$stage" ]]
    ;;
esac
wl-copy --type image/png < "$stage"
