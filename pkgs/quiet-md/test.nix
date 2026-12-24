{
  desktop,
  pkgs,
  ...
}:
desktop "quiet_md" "com.s1dashu.quietmd.desktop" null ''
  export HOME="$TMPDIR"
  mkdir notes
  "$root/bin/quiet" telemetry off
  status=0
  "$root/bin/quiet" ls --library "$PWD/notes" --json 2>error.json || status=$?
  test "$status" = 1
  ${pkgs.jq}/bin/jq -e '.error.code == "no_library"' error.json
''
