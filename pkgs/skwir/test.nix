{desktop, ...}:
  desktop "skwir" "org.skwir.skwir.desktop" null ''
    test -x "$root/bin/skw"
    test ! -e "$root/share/applications/org.skwir.skwir.view.desktop"
    export HOME="$TMPDIR/skwir-home" XDG_RUNTIME_DIR="$TMPDIR/skwir-run"
    mkdir -p "$HOME" "$XDG_RUNTIME_DIR"
    chmod 700 "$XDG_RUNTIME_DIR"
    printf '[core]\nstartup = "last"\n' > "$TMPDIR/skwir-settings.toml"
    "$root/bin/skwir" cmd settings.check "$(printf '{"file":"%s"}' "$TMPDIR/skwir-settings.toml")"
    "$root/lib/skwir/skwir-archive-worker" --probe
  ''
