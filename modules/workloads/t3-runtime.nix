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
    capabilities = home.local.ai.capabilities;
    headroom = home.local.ai.proxies.default or computeNetwork.endpoints.headroom;
  in {
    packages = lib.optionalAttrs (system == "x86_64-linux") {
      neko7-t3-runtime = let
        antigravity =
          if home.local.features.antigravity.enable
          then home.local.antigravity.package
          else
            import ../features/antigravity/_wrap.nix {
              inherit pkgs lib capabilities headroom;
              harness = home.local.agentHarness.package;
              agents = inputs.llm-agents.packages.${system};
            };
        baseT3 = pkgs.t3code.override {
          enableCodex = false;
          enableOpencode = false;
        };
        t3code =
          if inputs.agent-harness.ciPlaceholder or false
          then baseT3
          else
            inputs.agent-harness.lib.withT3Composer {
              t3code = baseT3;
              catalog = "${home.local.agentHarness.bootstrap}/share/agent-harness/composer.json";
            };
      in
        pkgs.buildEnv {
          name = "neko7-t3-runtime";
          paths = [t3code antigravity home.local.agentHarness.package pkgs.git pkgs.gh config.packages.direnv pkgs.coreutils pkgs.bash];
          pathsToLink = ["/bin"];
          passthru.info = {
            inherit (t3code) version;
            inherit (endpoint) port url;
          };
        };
    };
  };
}
