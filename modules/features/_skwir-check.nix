{
  lib,
  pkgs,
  profileWith,
  skwir,
}: let
  profile = options:
    profileWith {
      local.features.skwir.enable = true;
      local.skwir =
        {
          settings.core.startup = "last";
        }
        // options;
    };
  standalone = profile {};
  # Exercise viewer and bus arguments without starting a window or a portal.
  probe =
    (skwir.override {
      fileChooser = true;
      defaultFileManager = true;
    }).overrideAttrs (old: {
      postInstall =
        (old.postInstall or "")
        + ''
          cat > "$out/bin/skwir" <<'PROBE'
          #!${pkgs.runtimeShell}
          set -eu
          printf '%s\n' "''${0##*/}" "$@"
          cat "$XDG_CONFIG_HOME/skwir/settings.toml"
          PROBE
        '';
    });
  chooser = profile {
    package = probe;
    checkSettings = false;
    defaultFileManager = true;
    fileChooser.enable = true;
  };
  selected = user: lib.findFirst (pkg: lib.getName pkg == "skwir") (throw "Missing Skwir") user.home.packages;
  plain = selected standalone;
  portal = selected chooser;
  service = "dbus-1/services/org.freedesktop.impl.portal.desktop.skwir.service";
in
  assert plain.outPath == standalone.local.skwir.package.outPath;
  assert portal.outPath == chooser.local.skwir.package.outPath;
  assert !(standalone.xdg.configFile ? "skwir/settings.toml");
  assert chooser.xdg.dataFile.${service}.source == "${portal}/share/${service}";
    pkgs.runCommand "skwir-config" {} ''
      export HOME="$TMPDIR/foreign home" XDG_RUNTIME_DIR="$TMPDIR/run" XDG_CACHE_HOME="$TMPDIR/cache"
      export XDG_DATA_HOME="$TMPDIR/data" XDG_STATE_HOME="$TMPDIR/state"
      mkdir -m 700 "$HOME" "$XDG_RUNTIME_DIR" "$XDG_CACHE_HOME" "$XDG_DATA_HOME" "$XDG_STATE_HOME"
      unset XDG_CONFIG_HOME
      test ! -e "${plain}/share/${service}"
      settings=${plain}/etc/xdg/skwir/settings.toml
      ${plain}/bin/skwir cmd settings.check "{\"file\":\"$settings\"}"
      test ! -e "$HOME/.config/skwir/settings.toml"
      desktop=share/applications/org.skwir.skwir
      grep -Fx "Exec=${plain}/bin/skwir %f" "${plain}/$desktop.desktop"
      grep -Fx "Exec=${portal}/bin/skwir view %F" "${portal}/$desktop.view.desktop"
      grep -Fx "Exec=${portal}/bin/skwir --portal" "${portal}/share/${service}"
      check() {
        printf '%s\n' "''${1##*/}" "$2" > expected
        cat "$settings" >> expected
        "$1" "$2" > actual
        cmp expected actual
      }
      check ${portal}/bin/skwir --portal
      export XDG_CONFIG_HOME="$TMPDIR/other config"
      mkdir -p "$XDG_CONFIG_HOME/skwir" "$HOME/.config/skwir"
      printf 'invalid [' > "$HOME/.config/skwir/settings.toml"
      ln -s "$HOME/.config/skwir/settings.toml" "$XDG_CONFIG_HOME/skwir/settings.toml"
      chmod -R a-w "$XDG_CONFIG_HOME"
      trap 'chmod -R u+w "$XDG_CONFIG_HOME"' EXIT
      check ${portal}/bin/skw "file with spaces"
      check ${portal}/bin/skwir --portal
      ${plain}/bin/skwir cmd settings.check "{\"file\":\"$settings\"}"
      test -L "$XDG_CONFIG_HOME/skwir/settings.toml"
      grep -Fx 'invalid [' "$HOME/.config/skwir/settings.toml"
      touch "$out"
    ''
