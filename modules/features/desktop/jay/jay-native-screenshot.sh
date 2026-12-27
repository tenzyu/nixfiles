# Native full-compositor capture. Never touch the clipboard on capture failure.
set -euo pipefail
umask 077
stage="$(mktemp "${XDG_RUNTIME_DIR:?}/jay-native-screenshot.XXXXXX")"
trap 'rm -f -- "$stage"' EXIT
trap 'exit 129' HUP
trap 'exit 130' INT
trap 'exit 143' TERM
# Jay interprets the filename as a strftime format.
jay screenshot --format png "${stage//%/%%}"
[[ -s "$stage" ]]
wl-copy --type image/png < "$stage"
