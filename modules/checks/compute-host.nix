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
    deferredChecks = lib.optionalAttrs (system == "x86_64-linux") {
      multi-machine-lab.reason = "Compute integration VM";
      multi-machine-lab.check = import ./_compute-host/multi-machine-lab-test.nix {
        inherit inputs system;
      };
      platform-services.reason = "Compute integration VM";
      platform-services.check = import ./_compute-host/platform-services-test.nix {
        inherit inputs self system;
      };
      workload-lifecycle.reason = "Compute workload lifecycle VM";
      workload-lifecycle.check = import ./_compute-host/workload-lifecycle-test.nix {
        inherit inputs system;
      };
      tailnet-ingress.reason = "Compute network integration VM";
      tailnet-ingress.check = import ./_compute-host/tailnet-ingress-test.nix {
        inherit inputs self system;
      };
      compute-host-container.reason = "Compute host container integration VM";
      compute-host-container.check = import ./_compute-host/compute-host-test.nix {
        inherit inputs self system;
        api = config.networking.hosts.neko7.endpoints.incus-api;
        vm = false;
      };
    };
  };
}
