{
  perSystem = {
    config,
    pkgs,
    lib,
    ...
  }: let
    desktopFixture = config.hostFixtures.desktop;
    gamescopeFixture = config.hostFixtures.gamescope;
    home = gamescopeFixture.local.profiles.${desktopFixture.user};
    launcher = name: let
      app = lib.findFirst (p: lib.getName p == name) (throw "Missing ${name}") home.home.packages;
    in
      pkgs.writeText name app.text;
  in {
    checks.steam-gaming =
      pkgs.runCommand "steam-gaming-launch-tests" {
        nativeBuildInputs = [pkgs.bash pkgs.coreutils pkgs.diffutils];
      } ''
        ${pkgs.bash}/bin/bash ${../../features/steam/_steam/test-launch.sh} ${launcher "steam-gaming"} ${launcher "game-scope"}
        touch "$out"
      '';
  };
}
