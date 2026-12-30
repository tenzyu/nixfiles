{computeIdentity, ...}: let
  guide = "${computeIdentity.host}/execution.md";
in {
  flake.modules.nixos.execution-discovery = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.execution-discovery.enable {
      # Stable discoverable contract; all dynamic inventory remains with
      # native managers. No daemon, tool RPC, scheduler or per-repo adapter.
      environment.etc.${guide}.source = ./execution.md;
      environment.sessionVariables.NEKO7_EXECUTION_GUIDE = "/etc/${guide}";
    };
  };
}
