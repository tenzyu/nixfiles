{
  flake.wrappers.swaylock = {
    config,
    lib,
    wlib,
    ...
  }: {
    imports = [wlib.wrapperModules.swaylock];

    wrapperImplementation = lib.mkDefault "binary";
    # An empty generated config would bypass swaylock's native config lookup.
    flags."--config" = lib.mkIf (config.settings == {}) (lib.mkForce null);
  };

  perSystem = {
    config,
    lib,
    pkgs,
    ...
  }: let
    available = lib.meta.availableOn pkgs.stdenv.hostPlatform pkgs.swaylock;
  in {
    wrappers.packages.swaylock = !available;
    checks = lib.mkIf available {
      swaylock = pkgs.runCommand "swaylock-config" {nativeBuildInputs = [config.packages.swaylock];} ''
        export HOME="$TMPDIR/home"
        export XDG_CONFIG_HOME="$TMPDIR/config"
        export XDG_RUNTIME_DIR="$TMPDIR/runtime" WAYLAND_DISPLAY=swaylock-test-missing
        unset WAYLAND_SOCKET
        mkdir -m 555 "$HOME"
        mkdir -m 700 "$XDG_RUNTIME_DIR"

        check_lock_failure() {
          local status=0
          swaylock --daemonize --ready-fd=3 "$@" 3>ready 2>stderr || status=$?
          test "$status" -eq 1
          test ! -s ready
        }

        check_lock_failure
        # The version action exits successfully before contacting Wayland.
        # A bad option before it stops config processing instead.
        swaylock --version > version
        test -s version
        mkdir -p "$XDG_CONFIG_HOME/swaylock"
        printf '%s\n' 'color=112233' version > native
        chmod a-w native
        ln -s "$PWD/native" "$XDG_CONFIG_HOME/swaylock/config"
        chmod -R a-w "$XDG_CONFIG_HOME"
        swaylock > actual
        diff -u version actual

        custom="$TMPDIR/custom config"
        printf '%s\n' invalid-option version > "$custom"
        check_lock_failure -C "$custom"
        check_lock_failure --config "$custom"
        check_lock_failure "--config=$custom"
        printf '%s\n' color=445566 version > "$custom"
        check_custom_config() {
          swaylock "$@" --color=778899 > actual
          diff -u version actual
        }
        check_custom_config -C "$custom"
        check_custom_config --config "$custom"
        check_custom_config "--config=$custom"

        test -z "$(ls -A "$HOME")"
        touch "$out"
      '';
    };
  };
}
