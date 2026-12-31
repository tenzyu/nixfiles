{...}: {
  perSystem = {
    config,
    pkgs,
    lib,
    system,
    ...
  }: let
    computeFixture = config.hostFixtures.compute;
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      game-server-cli = let
        game =
          lib.findFirst (pkg: lib.getName pkg == "game")
          (throw "game CLI is not installed on the compute host")
          computeFixture.host.config.environment.systemPackages;
      in
        pkgs.runCommand "game-cli-admission" {nativeBuildInputs = [game pkgs.gnugrep];} ''
          game status ark | grep -F 'disabled in configuration'
          game status rust | grep -F 'disabled in configuration'
          for action in start stop restart update backup exec; do
            status=0
            game "$action" ark >output 2>&1 || status=$?
            test "$status" = 64
            grep -F 'Denied: ark is disabled in configuration' output
          done
          status=0
          game start >output 2>&1 || status=$?
          test "$status" = 2
          grep -F 'Unknown game:' output
          status=0
          game status 'unknown game' >output 2>&1 || status=$?
          test "$status" = 2
          grep -F 'Unknown game: unknown game' output
          touch "$out"
        '';
    };
  };
}
