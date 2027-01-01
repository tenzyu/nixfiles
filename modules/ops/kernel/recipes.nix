{
  config,
  self,
  ...
}: let
  seed = ./seed.py;
  kernelTarget = config.local.kernelTarget;
in {
  flake.lib.kernelSeed = seed;
  flake.lib.kernelCacheMounts = import ./_cache.nix;
  perSystem = {
    lib,
    config,
    pkgs,
    system,
    ...
  }: let
    kernelPkgs = self.nixosConfigurations.neko5.pkgs.stable;
    kernelTests = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.unions [
        (lib.fileset.fileFilter (f:
            (lib.hasPrefix "test" f.name && f.hasExt "py")
            || (lib.hasPrefix "test-" f.name && f.hasExt "sh"))
          ./.)
        ./generation.sh
        ./lab/incremental.py
        ./inventory.py
        ./lab/kbuild.sh
        ./latency.py
        ./proposal.py
        ./scan.py
        ./lab/seed-report.py
        ./seed.py
        ./lab/warm.py
      ];
    };
    recipes = lib.fileset.toSource {
      root = ./.;
      fileset = lib.fileset.unions [
        ./justfile
        ./build.sh
        ./lab/warm.sh
      ];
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
      kernel-tools = assert import ./_test-profile.nix lib;
        kernelPkgs.runCommandCC "ci-cache-producer-kernel" {
          nativeBuildInputs = [kernelPkgs.python3 kernelPkgs.ccache kernelPkgs.util-linux];
        } ''
          shopt -s nullglob
          for test in ${kernelTests}/{,lab/}test*.py; do python3 -B "$test"; done
          for test in ${kernelTests}/{,lab/}test-*.sh; do bash "$test"; done
          touch "$out"
        '';
      kernel-recipes =
        pkgs.runCommand "kernel-recipes" {
          nativeBuildInputs = [pkgs.just pkgs.python3];
        } ''
          cp ${../../../justfile} justfile
          mkdir -p modules/ops
          cp -r ${recipes} modules/ops/kernel
          cp -r ${../cli} modules/ops/cli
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
