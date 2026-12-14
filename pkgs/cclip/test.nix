{package, ...}: {
  nativeBuildInputs = [];
  script = ''
    test -x "$root/bin/cclip"
    test -x "$root/bin/cclipd"
  '';
}
