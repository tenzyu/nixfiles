{self, ...}: {
  perSystem = {
    lib,
    pkgs,
    system,
    ...
  }: let
    server = self.nixosConfigurations.neko7.config;
  in {
    deferredChecks = lib.optionalAttrs (system == "x86_64-linux") {
      neko7-mcp-vm.reason = "MCP backend and storage lifecycle VM";
      neko7-mcp-vm.check = import ./_neko7-mcp/neko7-mcp-vm.nix {
        inherit pkgs;
        module = self.modules.nixos.neko7-mcp;
        nixPackage = server.nix.package;
      };
    };
    checks = lib.optionalAttrs (system == "x86_64-linux") {
      neko7-mcp-measurement = pkgs.runCommand "neko7-mcp-measurement" {nativeBuildInputs = [pkgs.python3];} ''
        python3 ${../../../scripts/test-measure-neko7-mcp.py} ${../../../scripts/measure-neko7-mcp.py}
        touch "$out"
      '';
    };
  };
}
