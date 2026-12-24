{package, ...}: {
  script = ''
    "$root/bin/nixfiles-rom" --version | grep -Fx "rom ${package.version}"
  '';
}
