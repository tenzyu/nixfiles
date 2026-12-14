{desktop, ...}:
  desktop "quiet_md" "com.s1dashu.quietmd.desktop" null ''
    test -x "$root/bin/quiet"
    "$root/bin/quiet" --help >/dev/null
  ''
