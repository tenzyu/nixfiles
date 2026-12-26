top @ {self, ...}: {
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
      cache-producer = assert import ../../scripts/kernel/test-profile.nix lib;
        kernelPkgs.runCommandCC "ci-cache-producer" {
          nativeBuildInputs = [kernelPkgs.python3 kernelPkgs.ccache kernelPkgs.jq];
          passthru = let
            kernel = primary.boot.kernelPackages.kernel;
            rom = config.packages.operator-rom;
            endpoints = top.config.networking.hosts.neko7.endpoints;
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
          python3 -B ${../../scripts/kernel}/test.py
          python3 -B ${../../scripts/kernel}/test_proposal.py
          bash ${../../scripts/kernel}/test-generation.sh
          python3 -B ${../../scripts/ci}/test_kernel_hook.py
          bash ${../../scripts/ci/test-produce-kernel.sh} ${../../scripts/ci/produce-kernel.sh}
          touch "$out"
        '';

      splitcast-cache-cli = pkgs.runCommand "splitcast-cache-cli" {nativeBuildInputs = [pkgs.bash pkgs.coreutils pkgs.jq pkgs.gnused pkgs.gnugrep];} ''
        script=${../../scripts/ci/audit-splitcast-cache.sh}
        bash -n "$script"
        bash "$script" --help
        status=0
        bash "$script" --unknown-option || status=$?
        test "$status" = 2
        status=0
        bash "$script" --strict extra || status=$?
        test "$status" = 2
        bash ${../../scripts/ci/test-splitcast-cache.sh} "$script"
        touch "$out"
      '';
    };
  };
}
