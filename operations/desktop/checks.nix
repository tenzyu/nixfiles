{
  perSystem = {
    pkgs,
    lib,
    system,
    ...
  }: let
    tests = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.fileFilter (f: f.hasExt "py") ./.;
    };
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      memory-snapshot =
        pkgs.runCommand "memory-snapshot-tests" {
          nativeBuildInputs = [pkgs.python3];
        } ''
          for suite in ${tests}/test-*.py; do
            python3 -B "$suite"
          done
          touch "$out"
        '';
    };
  };
}
