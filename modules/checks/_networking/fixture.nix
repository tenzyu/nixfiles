{
  inputs,
  lib,
  computeProducer,
}: let
  withPort = endpoint: port: let
    candidate = inputs.flake-parts.lib.evalFlakeModule {inherit inputs;} {
      imports = [../../.];
      networking.hosts.${computeProducer}.endpoints.${endpoint}.port = lib.mkForce port;
    };
  in
    candidate.config.flake.nixosConfigurations.${computeProducer}.config;
in {
  inherit withPort;
  mcpChanged = withPort "mcp" 18789;
  assertContracts = label: contracts: body: let
    failures = lib.attrNames (lib.filterAttrs (_: passed: !passed) contracts);
  in
    assert lib.assertMsg (failures == []) ("${label} violations: " + builtins.toJSON failures); body;
}
