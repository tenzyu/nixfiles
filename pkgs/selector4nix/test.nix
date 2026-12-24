{package, ...}: {
  script = ''
    test -s "$root/share/licenses/selector4nix/LICENSE"
    "$root/bin/selector4nix" --version | grep -Fx "selector4nix ${package.version}"
  '';
}
