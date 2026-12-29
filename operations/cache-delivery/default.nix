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
      description = "Additional named outputs requested alongside the kernel.";
    };
    config.checks = lib.optionalAttrs (system == "x86_64-linux") {
      cache-producer = assert import ../../scripts/kernel/test-profile.nix lib;
        kernelPkgs.runCommandCC "ci-cache-producer" {
          nativeBuildInputs = [kernelPkgs.python3 kernelPkgs.ccache kernelPkgs.jq kernelPkgs.util-linux];
          passthru = import ./plan.nix {
            inherit lib;
            inherit (config) cacheInputs;
            kernel = primary.boot.kernelPackages.kernel;
            rom = config.packages.operator-rom;
            inherit (computeNetwork) endpoints;
          };
        } ''
          for test in ${../../scripts/kernel}/test*.py; do python3 -B "$test"; done
          for test in ${../../scripts/kernel}/test-*.sh; do bash "$test"; done
          python3 -B ${./.}/test_kernel_hook.py
          bash ${./test-produce-kernel.sh} ${./produce-kernel.sh}
          touch "$out"
        '';
    };
  };
}
