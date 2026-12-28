{
  perSystem = {
    config,
    desktopFixture,
    gamescopeFixture,
    lib,
    pkgs,
    system,
    ...
  }: let
    alacritty = config.packages.alacritty;
    gamescope = gamescopeFixture.home-manager.users.${desktopFixture.user};
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      alacritty-config =
        assert (desktopFixture.package "alacritty").outPath == alacritty.outPath;
        assert lib.elem gamescope.local.alacritty.package gamescope.home.packages;
          pkgs.runCommand "alacritty-config" {
            nativeBuildInputs = [pkgs.xvfb-run];
          } ''
            export HOME="$TMPDIR/home" XDG_RUNTIME_DIR="$TMPDIR/runtime"
            mkdir -m700 "$HOME" "$XDG_RUNTIME_DIR"
            export LIBGL_ALWAYS_SOFTWARE=1 LD_LIBRARY_PATH=${lib.makeLibraryPath [pkgs.mesa]}
            export LIBGL_DRIVERS_PATH=${pkgs.mesa}/lib/dri
            export __EGL_VENDOR_LIBRARY_DIRS=${pkgs.mesa}/share/glvnd/egl_vendor.d
            timeout 30 xvfb-run -a ${lib.getExe alacritty} -vv -e true > log 2>&1 || { cat log; exit 1; }
            grep -F 'catppuccin-mocha.toml' log
            grep -F 'Padding: 10 x 10' log
            grep -F 'Loading "FiraCode Nerd Font"' log
            grep -F 'osc52 = "OnlyCopy"' ${alacritty}/alacritty-config.toml
            grep -F 'catppuccin-mocha.toml' ${gamescope.local.alacritty.package}/alacritty-config.toml
            if grep -F 'osc52' ${gamescope.local.alacritty.package}/alacritty-config.toml; then exit 1; fi
            touch "$out"
          '';
    };
  };
}
