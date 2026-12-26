{inputs, ...}: {
  perSystem = {
    system,
    lib,
    ...
  }: {
    deferredChecks = lib.optionalAttrs (inputs.splitcast.checks ? ${system}) {
      splitcast-configs.reason = "Upstream SplitCast binary selfcheck and configuration validation (on demand)";
      splitcast-configs.check = inputs.splitcast.checks.${system}.configs;
    };
  };
}
