{package, ...}: {
  script = ''
    for program in cclip cclipd; do
      "$root/bin/$program" -V 2>&1 | grep -F "$program version ${package.version},"
    done
    status=0
    "$root/bin/cclip" -d "$TMPDIR/missing.db" list || status=$?
    test "$status" = 1
    test ! -e "$TMPDIR/missing.db"
  '';
}
