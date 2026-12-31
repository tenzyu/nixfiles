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
          swaylock --debug --daemonize --ready-fd=3 "$@" 3>ready 2>stderr || status=$?
          test "$status" -eq 1
          grep -F 'Unable to connect to the compositor.' stderr
          test ! -s ready
        }

        swaylock --version | grep -F 'swaylock version '
        check_lock_failure

        mkdir -p "$XDG_CONFIG_HOME/swaylock"
        printf '%s\n' 'color=112233' > "$XDG_CONFIG_HOME/swaylock/config"
        chmod -R a-w "$XDG_CONFIG_HOME"
        check_lock_failure
        grep -F 'Config Line #1: color=112233' stderr

        custom="$TMPDIR/custom config"
        printf '%s\n' 'color=445566' > "$custom"
        check_custom_config() {
          check_lock_failure "$@" --color=778899
          grep -F 'Config Line #1: color=445566' stderr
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
