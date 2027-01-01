{
  config,
  inputs,
  ...
}: let
  defaultHeadroom = config.local.compute.network.endpoints.headroom;
in {
  flake.modules.user.antigravity = {
    config,
    lib,
    pkgs,
    ...
  }: let
    headroom = config.local.ai.proxies.default or defaultHeadroom;
  in {
    options.local.antigravity.package = lib.mkOption {
      type = lib.types.package;
      default = import ./_wrap.nix {
        inherit pkgs lib headroom;
        inherit (config.local) ai;
        harness = config.local.agentHarness.package;
        agents = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system};
      };
      description = "Antigravity CLI for T3 distribution, independent of Home enablement.";
    };
  };
}
