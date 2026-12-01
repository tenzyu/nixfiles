{inputs, self, ...}: {
  perSystem = {system, lib, ...}: {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      multi-machine-lab = import ../compute-platform/multi-machine-lab-test.nix {
        inherit inputs system;
      };
      platform-services = import ../compute-platform/platform-services-test.nix {
        inherit inputs self system;
      };
      workload-lifecycle = import ../compute-platform/workload-lifecycle-test.nix {
        inherit inputs system;
      };
      tailnet-ingress = import ../compute-platform/tailnet-ingress-test.nix {
        inherit inputs self system;
      };
      compute-host-container = import ../compute-platform/compute-host-test.nix {
        inherit inputs self system;
        vm = false;
      };
    };
  };
}
