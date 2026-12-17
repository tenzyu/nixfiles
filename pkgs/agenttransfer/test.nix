{...}: {
  script = ''
    "$root/bin/agenttransfer" version | grep -q '^agenttransfer '
    test -s "$root/share/licenses/agenttransfer/LICENSE"
  '';
}
