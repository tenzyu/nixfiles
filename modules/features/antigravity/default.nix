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
    capabilities = config.local.ai.capabilities;
    headroom = config.local.ai.proxies.default or defaultHeadroom;
  in {
    options.local.antigravity.package = lib.mkOption {
      type = lib.types.package;
      default = import ./_wrap.nix {
        inherit pkgs lib capabilities headroom;
        harness = config.local.agentHarness.package;
        agents = inputs.llm-agents.packages.${pkgs.stdenv.hostPlatform.system};
      };
      description = "Wrapped Antigravity CLI package (agy and optional headroom_retrieve).";
    };

    # Do not duplicate agy into home.packages; consumers such as neko7-t3-runtime
    # read local.antigravity.package when local.features.antigravity.enable is set.
    config = lib.mkIf config.local.features.antigravity.enable {};
  };
}
