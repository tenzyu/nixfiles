{
  desktop,
  pkgs,
  ...
}:
desktop "sysman" "sysman.desktop" null ''
  export HOME="$TMPDIR"
  "$root/bin/sysmand" --once > records
  ${pkgs.jq}/bin/jq -se 'map(.type) == ["meta", "sample"]' records
  test ! -e "$root/bin/sysman-helper"
''
