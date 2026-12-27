{
  perSystem = {pkgs, ...}: let
    fixture = import ./_commands/minecraft-backup/tests/fixture.nix {inherit pkgs;};
  in {
    checks.game-backup-minecraft =
      pkgs.runCommand "game-backup-minecraft-tests" {
        nativeBuildInputs = [pkgs.coreutils pkgs.python3];
      } ''
        python3 ${./_commands/minecraft-backup/tests/test-archive-checks.py} ${./_commands/minecraft-backup/archive-checks.py}
        # Per-operation timeouts and fixture barriers detect stalled scenarios.
        # The suite-wide watchdog only bounds catastrophic hangs; cumulative
        # runtime varies with concurrent builds on shared CI runners.
        time timeout --verbose --kill-after=10s 5m ${fixture.runner}
        touch "$out"
      '';
  };
}
