{
  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: let
    recipes = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.unions [./justfile ./proposal.py ./build.sh ./warm.sh];
    };
  in {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      kernel-recipes =
        pkgs.runCommand "kernel-recipes" {
          nativeBuildInputs = [pkgs.just pkgs.python3];
        } ''
          cp ${../../justfile} justfile
          mkdir operations
          cp -r ${recipes} operations/kernel
          just kernel > help
          just --list kernel > recipes
          diff -u recipes help
          just kernel config --help
          just --dry-run kernel build
          just --dry-run kernel verify before.json after.json
          for mode in lab warm; do
            if just kernel "$mode" unknown 2>error; then exit 1; fi
            grep -F "Usage: just kernel $mode" error
          done
          touch "$out"
        '';
    };
  };
}
