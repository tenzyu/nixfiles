{
  pkgs,
  packages,
}: let
  check = name: nativeBuildInputs: script:
    pkgs.runCommand "package-${name}" {
      nativeBuildInputs = nativeBuildInputs ++ [pkgs.patchelf pkgs.glibc.bin];
      root = packages.${name};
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
      ${script}
      touch "$out"
    '';

  desktop = name: bin: desktopId: extra:
    check name [pkgs.desktop-file-utils] ''
      test -x "$root/bin/${bin}"
      desktopFile="$root/share/applications/${desktopId}"
      desktop-file-validate "$desktopFile"
      if grep -q '^MimeType=' "$desktopFile"; then
        echo "Unexpected MIME registration: $desktopFile" >&2
        exit 1
      fi
      for path in share/xdg-desktop-portal share/dbus-1 share/autostart lib/systemd; do
        test ! -e "$root/$path"
      done
      ${extra}
    '';
in {
  package-skwir = desktop "skwir" "skwir" "org.skwir.skwir.desktop" ''
    test -x "$root/bin/skw"
    test ! -e "$root/share/applications/org.skwir.skwir.view.desktop"
    export HOME="$TMPDIR/skwir-home" XDG_RUNTIME_DIR="$TMPDIR/skwir-run"
    mkdir -p "$HOME" "$XDG_RUNTIME_DIR"
    chmod 700 "$XDG_RUNTIME_DIR"
    printf '[core]\nstartup = "last"\n' > "$TMPDIR/skwir-settings.toml"
    "$root/bin/skwir" cmd settings.check "$(printf '{"file":"%s"}' "$TMPDIR/skwir-settings.toml")"
    "$root/lib/skwir/skwir-archive-worker" --probe
  '';
  package-zex = desktop "zex" "zex" "zex.desktop" "";
  package-tty7 = desktop "tty7" "tty7-app" "tty7.desktop" ''
    test -x "$root/bin/tty7"
    "$root/bin/tty7" --version
    test -d "$root/bin/completions"
  '';
  package-quiet-md = desktop "quiet-md" "quiet_md" "com.s1dashu.quietmd.desktop" ''
    test -x "$root/bin/quiet"
    "$root/bin/quiet" --help >/dev/null
  '';
  package-aviary = desktop "aviary" "aviary" "aviary.desktop" "";
  package-sysman = desktop "sysman" "sysman" "sysman.desktop" ''
    test -x "$root/bin/sysmand"
    "$root/bin/sysmand" --help >/dev/null
    test ! -e "$root/bin/sysman-helper"
  '';
  package-herdr = check "herdr" [] ''
    export HOME="$TMPDIR/herdr-home"
    mkdir -p "$HOME"
    "$root/bin/herdr" --version | grep -Fx "herdr ${packages.herdr.version}"
    test -s "$root/share/zsh/site-functions/_herdr"
    test -s "$root/share/skills/herdr/herdr/SKILL.md"
    test -d "$root/share/herdr/integrations"
  '';
  package-cclip = check "cclip" [] ''
    test -x "$root/bin/cclip"
    test -x "$root/bin/cclipd"
  '';
  package-fileman = check "fileman" [pkgs.desktop-file-utils] ''
    test -x "$root/bin/fileman"
    desktop-file-validate "$root/share/applications/dev.fileman.Files.desktop"
  '';
}
