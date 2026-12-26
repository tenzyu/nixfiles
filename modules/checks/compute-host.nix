{
  config,
  inputs,
  self,
  ...
}: {
  perSystem = {
    system,
    lib,
    ...
  }: {
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      multi-machine-lab = import ./_compute-host/multi-machine-lab-test.nix {
        inherit inputs system;
      };
      platform-services = import ./_compute-host/platform-services-test.nix {
        inherit inputs self system;
      };
      workload-lifecycle = import ./_compute-host/workload-lifecycle-test.nix {
        inherit inputs system;
      };
      tailnet-ingress = import ./_compute-host/tailnet-ingress-test.nix {
        inherit inputs self system;
      };
      compute-host-container = import ./_compute-host/compute-host-test.nix {
        inherit inputs self system;
        api = config.networking.hosts.neko7.endpoints.incus-api;
        vm = false;
      };
    };
  };
}
