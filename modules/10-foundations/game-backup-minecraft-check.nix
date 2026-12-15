{
  perSystem = {pkgs, ...}: let
    fixture = import ../../tests/minecraft-backup/fixture.nix {inherit pkgs;};
  in {
    checks.game-backup-minecraft =
      pkgs.runCommand "game-backup-minecraft-tests" {
        nativeBuildInputs = [pkgs.coreutils pkgs.python3];
      } ''
        python3 ${../../tests/minecraft-backup/test-archive-checks.py} ${../50-features/game-servers/_internal/minecraft-backup/archive-checks.py}
        # Per-operation timeouts and fixture barriers detect stalled scenarios.
        # The suite-wide watchdog only bounds catastrophic hangs; cumulative
        # runtime varies with concurrent builds on shared CI runners.
        time timeout --verbose --kill-after=10s 5m ${fixture.runner}
        touch "$out"
      '';
  };
}
