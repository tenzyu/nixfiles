{package, ...}: {
  nativeBuildInputs = [];
  script = ''
    export HOME="$TMPDIR/herdr-home"
    mkdir -p "$HOME"
    "$root/bin/herdr" --version | grep -Fx "herdr ${package.version}"
    test -s "$root/share/zsh/site-functions/_herdr"
    test -s "$root/share/skills/herdr/herdr/SKILL.md"
    test -d "$root/share/herdr/integrations"
  '';
}
