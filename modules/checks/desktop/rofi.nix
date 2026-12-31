{
  perSystem = {
    config,
    lib,
    pkgs,
    system,
    ...
  }: let
    desktopFixture = config.hostFixtures.desktop;
    rofi = config.packages.rofi;
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      rofi-config = assert (desktopFixture.package "rofi").outPath == rofi.outPath;
        pkgs.runCommand "rofi-config" {
          nativeBuildInputs = [pkgs.xvfb-run];
        } ''
          export HOME="$TMPDIR/home" XDG_RUNTIME_DIR="$TMPDIR/runtime"
          mkdir -m700 "$HOME" "$XDG_RUNTIME_DIR"
          xvfb-run -a ${lib.getExe rofi} -dump-theme > theme
          grep -E 'base: +rgba \( 30, 30, 46, 100 % \)' theme
          grep -E 'background: +var\(base\)' theme
          xvfb-run -a ${lib.getExe rofi} -terminal alacritty -dump-config > config
          grep -F 'terminal: "alacritty";' config
          touch "$out"
        '';
    };
  };
}
