{
  perSystem = {pkgs, ...}: let
    fixture = import ../../tests/minecraft-backup/fixture.nix {inherit pkgs;};
  in {
    checks.game-backup-minecraft =
      pkgs.runCommand "game-backup-minecraft-tests" {
        nativeBuildInputs = [pkgs.coreutils pkgs.python3];
      } ''
        python3 ${../../tests/minecraft-backup/test-archive-checks.py} ${../../modules/50-features/game-servers/_internal/minecraft-backup/archive-checks.py}
        timeout 70s ${fixture.runner}
        touch "$out"
      '';
  };
}
