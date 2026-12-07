check_app() {
  local root="$1" bin="$2" desktop="$3"
  test -x "$root/bin/$bin"
  test -f "$root/share/applications/$desktop"
  desktop-file-validate "$root/share/applications/$desktop"
  if grep -q '^MimeType=' "$root/share/applications/$desktop"; then
    echo "Unexpected MIME registration: $desktop" >&2
    return 1
  fi
  test ! -e "$root/share/xdg-desktop-portal"
  test ! -e "$root/share/dbus-1"
  test ! -e "$root/share/autostart"
  test ! -e "$root/lib/systemd"
}
