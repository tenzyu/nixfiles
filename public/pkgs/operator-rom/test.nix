{package, ...}: {
  patched = true;
  script = ''
    "$root/bin/nixfiles-rom" --version | grep -Fx "rom ${package.version}"
  '';
}
