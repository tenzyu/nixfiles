{config, ...}: let
  seed = ./seed.py;
  kernelTarget = config.local.kernelTarget;
in {
  flake.lib.kernelSeed = seed;
  perSystem = {
    lib,
    config,
    pkgs,
    system,
    ...
  }: let
    recipes = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.unions [./justfile ./build.sh ./warm.sh];
    };
  in {
    packages = lib.optionalAttrs (system == "x86_64-linux") {
      kernel-seed = pkgs.writeShellApplication {
        name = "kernel-seed";
        text = ''exec ${pkgs.python3}/bin/python3 ${seed} "$@"'';
      };
      kernel-proposal = pkgs.writeShellApplication {
        name = "kernel-proposal";
        runtimeInputs = [pkgs.nix];
        text = ''
          export KERNEL_TARGET=${lib.escapeShellArg kernelTarget.host}
          export KERNEL_MANIFEST=${lib.escapeShellArg kernelTarget.manifest}
          exec ${pkgs.python3}/bin/python3 ${./proposal.py} "$@"
        '';
      };
    };
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      kernel-recipes =
        pkgs.runCommand "kernel-recipes" {
          nativeBuildInputs = [pkgs.just pkgs.python3];
        } ''
          cp ${../../../justfile} justfile
          mkdir -p modules/ops
          cp -r ${recipes} modules/ops/kernel
          chmod u+w modules/ops/kernel modules/ops/kernel/justfile
          just kernel > help
          just --list kernel > recipes
          diff -u recipes help
          substituteInPlace modules/ops/kernel/justfile --replace-fail "nix run .#kernel-proposal --" "${lib.getExe config.packages.kernel-proposal}"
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
