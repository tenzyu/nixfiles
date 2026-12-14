{desktop, ...}:
  desktop "sysman" "sysman.desktop" null ''
    test -x "$root/bin/sysmand"
    "$root/bin/sysmand" --help >/dev/null
    test ! -e "$root/bin/sysman-helper"
  ''
