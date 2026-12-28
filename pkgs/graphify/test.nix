{pkgs, ...}: {
  nativeBuildInputs = [pkgs.python3];
  script = ''
    export HOME="$TMPDIR"
    python3 ${./test.py} "$root/bin/graphify"
  '';
}
