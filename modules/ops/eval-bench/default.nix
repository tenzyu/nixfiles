{
  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: let
    evalBench = pkgs.writeShellApplication {
      name = "eval-bench";
      runtimeInputs = [pkgs.git pkgs.nix pkgs.python3];
      text = ''
        exec python3 ${./benchmark.py} "$@"
      '';
    };
  in
    lib.optionalAttrs (system == "x86_64-linux") {
      packages.eval-bench = evalBench;
      checks.eval-bench =
        pkgs.runCommand "eval-bench-tests" {
          nativeBuildInputs = [pkgs.git pkgs.python3];
        } ''
          python3 -B ${./test_benchmark.py} ${./benchmark.py}
          touch "$out"
        '';
    };
}
