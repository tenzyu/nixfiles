{config, ...}: let
  computeIdentity = config.local.compute.identity;
  guide = "${computeIdentity.deploymentPrefix}/execution.md";
in {
  flake.modules.nixos.execution-discovery = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.execution-discovery.enable {
      environment.etc.${guide}.source = ./execution.md;
      environment.sessionVariables.NEKO7_EXECUTION_GUIDE = "/etc/${guide}";
    };
  };
}
