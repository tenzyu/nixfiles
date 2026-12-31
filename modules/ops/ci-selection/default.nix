{
  perSystem = {
    pkgs,
    lib,
    system,
    ...
  }: {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      eval-checks = pkgs.runCommand "eval-checks" {nativeBuildInputs = [pkgs.jq];} ''
        bash ${./test-eval-checks.sh} ${./eval-checks.sh}
        touch "$out"
      '';

      ci-plan = pkgs.runCommand "ci-plan" {nativeBuildInputs = [pkgs.gitMinimal pkgs.python3];} ''
        python3 -B ${lib.fileset.toSource {
          root = ./.;
          fileset = lib.fileset.unions [./plan.py ./test_plan.py];
        }}/test_plan.py
        touch "$out"
      '';
    };
  };
}
