{...}: {
  nativeBuildInputs = [];
  script = ''
    test -s "$root/share/licenses/selector4nix/LICENSE"
    "$root/bin/selector4nix" --help >/dev/null
  '';
}
