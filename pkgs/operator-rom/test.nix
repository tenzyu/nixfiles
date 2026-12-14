{...}: {
  nativeBuildInputs = [];
  script = ''
    test -L "$root/bin/nixfiles-rom"
    test -x "$root/bin/nixfiles-rom"
    "$root/bin/nixfiles-rom" --help >/dev/null
  '';
}
