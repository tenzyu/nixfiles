{
  config,
  inputs,
  self,
  ...
}: let
  computeNetwork = config.local.compute.network;
  endpoint = computeNetwork.endpoints.t3code;
  hostName = config.local.compute.host;
in {
  perSystem = {
    config,
    lib,
    system,
    ...
  }: let
    pkgs = inputs.nixpkgs.legacyPackages.${system};
    host = self.nixosConfigurations.${hostName};
    user = "tenzyu";
    home = host.config.local.profiles.${user};
  in {
    packages = lib.optionalAttrs (system == "x86_64-linux") {
      neko7-t3-runtime = let
        baseT3 = pkgs.t3code.override {
          enableCodex = false;
          enableOpencode = false;
        };
        t3code = import ../features/agent-harness/_t3 {t3code = baseT3;};
      in
        pkgs.buildEnv {
          name = "neko7-t3-runtime";
          paths = [t3code home.local.antigravity.package home.local.agentHarness.package pkgs.git pkgs.gh config.packages.direnv pkgs.coreutils pkgs.bash];
          pathsToLink = ["/bin"];
          passthru.info = {
            inherit (t3code) version;
            inherit (endpoint) port url;
          };
        };
    };
  };
}
