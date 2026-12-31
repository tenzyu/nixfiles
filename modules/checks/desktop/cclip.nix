{
  perSystem = {
    config,
    lib,
    pkgs,
    system,
    ...
  }: let
    desktopFixture = config.hostFixtures.desktop;
    inherit (desktopFixture) package hm;
  in {
    checks =
      lib.optionalAttrs (system == "x86_64-linux") {
        cclip-start =
          pkgs.runCommand "cclip-start" {
            nativeBuildInputs = [pkgs.util-linux];
          } ''
            export XDG_DATA_HOME="$TMPDIR/data"
            export PATH="$PWD:$PATH"
            cat > cclipd <<'EOF'
            #!${pkgs.bash}/bin/bash
            printf '%s\n' "$@" > args
            EOF
            chmod +x cclipd
            mkdir -p "$XDG_DATA_HOME/cclip"
            chmod 755 "$XDG_DATA_HOME/cclip"
            bash -euo pipefail ${../../features/cclip/_cclip/cclip-start.sh}
            test "$(stat -c %a "$XDG_DATA_HOME/cclip")" = 700
            printf "%s\n" -c 512 -P 160 | diff - <(head -4 args)
            if grep -Ex -- '-p|-S' args; then exit 1; fi
            rm args
            flock "$XDG_DATA_HOME/cclip/capture.lock" bash -euo pipefail ${../../features/cclip/_cclip/cclip-start.sh}
            test ! -e args
            touch "$out"
          '';
      }
      // lib.optionalAttrs (system == "x86_64-linux" && hm.local.features.cclip.enable) {
        cclip-data-control =
          pkgs.runCommand "cclip-ext-data-control" {
            nativeBuildInputs = [pkgs.python3];
          } ''
            test -x ${package "cclip-start"}/bin/cclip-start
            python3 ${../../features/cclip/_cclip/test-cclip-data-control.py} ${package "cclip"}/bin
            touch "$out"
          '';
      };
  };
}
