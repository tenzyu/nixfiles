{
  pkgs,
  packages,
}: let
  check = name: package: let
    contract = import (../../pkgs + "/${name}/test.nix") {
      inherit pkgs package desktop;
    };
  in {
    patched = contract.patched or false;
    drv =
      pkgs.runCommand "package-${name}" {
        nativeBuildInputs = (contract.nativeBuildInputs or []) ++ [pkgs.patchelf pkgs.glibc.bin];
        root = package;
      } ''
        while IFS= read -r -d "" binary; do
          if ! patchelf --print-interpreter "$binary" >/dev/null 2>&1; then
            continue
          fi
          if ! links=$(env -u LD_LIBRARY_PATH -u LD_PRELOAD ldd -r "$binary" 2>&1) ||
            grep -Eq 'not found|undefined symbol' <<< "$links"; then
            printf '%s\n%s\n' "$binary" "$links" >&2
            exit 1
          fi
        done < <(find "$root" -type f -executable -print0)
        ${contract.script}
        touch "$out"
      '';
  };
  desktop = bin: desktopId: mimeLine: extra: {
    nativeBuildInputs = [pkgs.desktop-file-utils];
    script = ''
      test -x "$root/bin/${bin}"
      desktopFile="$root/share/applications/${desktopId}"
      desktop-file-validate "$desktopFile"
      ${
        if mimeLine == null
        then ''
          if grep -q '^MimeType=' "$desktopFile"; then
            echo "Unexpected MIME registration: $desktopFile" >&2
            exit 1
          fi
        ''
        else ''
          grep -Fx '${mimeLine}' "$desktopFile"
        ''
      }
      for path in share/xdg-desktop-portal share/dbus-1 share/autostart lib/systemd; do
        test ! -e "$root/$path"
      done
      ${extra}
    '';
  };
  tests =
    pkgs.lib.mapAttrs' (name: package:
      pkgs.lib.nameValuePair ("package-" + name) (check name package))
    packages;
  select = patched:
    builtins.mapAttrs (_: test: test.drv)
    (pkgs.lib.filterAttrs (_: test: test.patched == patched) tests);
in {
  checks = select false;
  patchedChecks = select true;
}
