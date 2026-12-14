{desktop, ...}:
  desktop "tty7-app" "tty7.desktop" null ''
    test -x "$root/bin/tty7"
    "$root/bin/tty7" --version
    test -d "$root/bin/completions"
  ''
