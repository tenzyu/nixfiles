{
  perSystem = {
    pkgs,
    lib,
    system,
    ...
  }: {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      memory-snapshot =
        pkgs.runCommand "memory-snapshot-tests" {
          nativeBuildInputs = [pkgs.python3];
        } ''
          for suite in ${./.}/test-*.py; do
            python3 -B "$suite"
          done
          touch "$out"
        '';
    };
  };
}
