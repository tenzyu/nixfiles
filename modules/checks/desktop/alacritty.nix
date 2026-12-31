{
  perSystem = {
    config,
    lib,
    pkgs,
    system,
    ...
  }: let
    desktopFixture = config.hostFixtures.desktop;
    gamescopeFixture = config.hostFixtures.gamescope;
    alacritty = config.packages.alacritty;
    gamescope = gamescopeFixture.local.profiles.${desktopFixture.user};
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
            timeout 30 xvfb-run -a ${lib.getExe alacritty} -vv -e ${pkgs.bash}/bin/bash -c '${pkgs.fontconfig}/bin/fc-match -f "%{file}" "FiraCode Nerd Font" > "$HOME/font"' > log 2>&1 || { cat log; exit 1; }
            grep -F 'catppuccin-mocha.toml' log
            grep -F 'Padding: 10 x 10' log
            grep -F "${pkgs.nerd-fonts.fira-code}/share/fonts/" "$HOME/font"
            echo 'window.padding = { x = 12, y = 14 }' > override.toml
            timeout 30 xvfb-run -a ${lib.getExe alacritty} -vv --config-file "$PWD/override.toml" -e true > override.log 2>&1
            grep -F 'Padding: 12 x 14' override.log
            grep -F 'osc52 = "OnlyCopy"' ${alacritty}/alacritty-config.toml
            grep -F 'catppuccin-mocha.toml' ${gamescope.local.alacritty.package}/alacritty-config.toml
            if grep -F 'osc52' ${gamescope.local.alacritty.package}/alacritty-config.toml; then exit 1; fi
            touch "$out"
          '';
    };
  };
}
