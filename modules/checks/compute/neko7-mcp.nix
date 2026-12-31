{self, ...}: {
  perSystem = {
    config,
    lib,
    pkgs,
    system,
    ...
  }: let
    computeFixture = config.hostFixtures.compute;
  in {
    deferredChecks = lib.optionalAttrs (system == "x86_64-linux") {
      neko7-mcp-vm.runBy = "stateful";
      neko7-mcp-vm.reason = "MCP backend and storage lifecycle VM";
      neko7-mcp-vm.check = import ../../features/neko7-mcp/_neko7-mcp/neko7-mcp-vm.nix {
        inherit pkgs;
        module = self.modules.nixos.neko7-mcp;
        nixPackage = computeFixture.host.config.nix.package;
      };
    };
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      neko7-mcp-measurement = pkgs.runCommand "neko7-mcp-measurement" {nativeBuildInputs = [pkgs.python3];} ''
        python3 ${../../features/neko7-mcp/_neko7-mcp/test-measure-neko7-mcp.py} ${../../features/neko7-mcp/_neko7-mcp/measure-neko7-mcp.py}
        touch "$out"
      '';
    };
  };
}
