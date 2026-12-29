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
    delivery = cacheInputs:
      import ./plan.nix {
        inherit lib;
        inherit cacheInputs;
        kernel = primary.boot.kernelPackages.kernel;
        rom = config.packages.operator-rom;
        inherit (computeNetwork) endpoints;
      };
    primary = self.nixosConfigurations.neko5.config;
    kernelPkgs = self.nixosConfigurations.neko5.pkgs.stable;
  in {
    options.cacheInputs = lib.mkOption {
      type = lib.types.lazyAttrsOf lib.types.package;
      default = {};
      description = "Additional named outputs requested alongside the kernel.";
    };
    config.checks = lib.optionalAttrs (system == "x86_64-linux") {
      cache-producer = assert import ../../operations/kernel/test-profile.nix lib;
        kernelPkgs.runCommandCC "ci-cache-producer" {
          nativeBuildInputs = [kernelPkgs.python3 kernelPkgs.ccache kernelPkgs.jq kernelPkgs.util-linux];
          passthru = delivery config.cacheInputs;
        } ''
          for test in ${../../operations/kernel}/test*.py; do python3 -B "$test"; done
          for test in ${../../operations/kernel}/test-*.sh; do bash "$test"; done
          python3 -B ${./.}/test_notify_hook.py
          export fixture_requests='${builtins.toJSON
            (delivery {
              jay = null;
              extra = null;
            }).requests}'
          bash ${./test-build-outputs.sh} ${./build-outputs.sh}
          touch "$out"
        '';
    };
  };
}
