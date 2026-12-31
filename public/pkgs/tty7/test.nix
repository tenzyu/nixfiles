{
  desktop,
  package,
  ...
}:
desktop "tty7-app" "tty7.desktop" null ''
  "$root/bin/tty7" --version | grep -Fx "tty7 ${package.version}"
  test -d "$root/bin/completions"
''
