{inputs, ...}: {
  perSystem = {
    system,
    lib,
    ...
  }: {
    deferredChecks = lib.optionalAttrs (inputs.splitcast.checks ? ${system}) {
      splitcast-configs.runBy = "on-demand";
      splitcast-configs.reason = "Upstream SplitCast binary selfcheck and configuration validation";
      splitcast-configs.check = inputs.splitcast.checks.${system}.configs;
    };
  };
}
