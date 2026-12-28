{
  self,
  computeNetwork,
  ...
}: {
  perSystem = {
    pkgs,
    lib,
    config,
    system,
    ...
  }: let
    primary = self.nixosConfigurations.neko5.config;
    kernelPkgs = self.nixosConfigurations.neko5.pkgs.stable;
  in {
    options.cacheInputs = lib.mkOption {
      type = lib.types.lazyAttrsOf lib.types.package;
      default = {};
      description = "Additional named outputs requested and published with the kernel.";
    };
    config.checks = lib.optionalAttrs (system == "x86_64-linux") {
      kernel-recipes =
        pkgs.runCommand "kernel-recipes" {
          nativeBuildInputs = [pkgs.just pkgs.python3];
        } ''
          cp ${../../justfile} justfile
          mkdir scripts
          cp -r ${../../scripts/kernel} scripts/kernel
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

      cache-producer = assert import ../../scripts/kernel/test-profile.nix lib;
        kernelPkgs.runCommandCC "ci-cache-producer" {
          nativeBuildInputs = [kernelPkgs.python3 kernelPkgs.ccache kernelPkgs.jq kernelPkgs.util-linux];
          passthru = let
            kernel = primary.boot.kernelPackages.kernel;
            rom = config.packages.operator-rom;
            inherit (computeNetwork) endpoints;
            jobs =
              [(lib.nameValuePair "rom" rom)]
              ++ lib.mapAttrsToList (name: package:
                assert lib.assertMsg (builtins.match "[a-z][a-z0-9-]*" name != null && !(lib.elem name ["rom" "result" "monitor" "kernel" "modules"])) "Invalid cache input: ${name}";
                  lib.nameValuePair name package)
              config.cacheInputs
              ++ [(lib.nameValuePair "result" kernel)];
            targets = lib.listToAttrs jobs;
            kernelOutputs = {
              kernel = "out";
              modules = "modules";
            };
          in {
            inherit targets;
            requests =
              map (job: {
                root = job.name;
                outputs = lib.optionalString (job.name == "result") "^${lib.concatStringsSep "," (lib.attrValues kernelOutputs)}";
              })
              jobs;
            plan = assert kernel.isZen && kernel.meta.license.spdxId == "GPL-2.0-only"; {
              cachePort = endpoints.nix-cache.port;
              notifyPort = endpoints.kernel-notify.port;
              config = kernel.configfile.outPath;
              outputs =
                lib.mapAttrs (_: package: package.outPath) (removeAttrs targets ["result"])
                // lib.mapAttrs (_: output: kernel.${output}.outPath) kernelOutputs
                // {monitor = rom.monitor.outPath;};
            };
          };
        } ''
          for test in ${../../scripts/kernel}/test*.py; do python3 -B "$test"; done
          for test in ${../../scripts/kernel}/test-*.sh; do bash "$test"; done
          python3 -B ${../../scripts/ci}/test_kernel_hook.py
          bash ${../../scripts/ci/test-produce-kernel.sh} ${../../scripts/ci/produce-kernel.sh}
          touch "$out"
        '';
    };
  };
}
