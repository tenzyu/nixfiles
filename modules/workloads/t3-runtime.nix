{
  config,
  inputs,
  ...
}: let
  computeNetwork = config.local.compute.network;
  endpoint = computeNetwork.endpoints.t3code;
  host = config.flake.nixosConfigurations.${config.local.compute.host};
in {
  perSystem = {
    config,
    lib,
    system,
    ...
  }: let
    pkgs = inputs.nixpkgs.legacyPackages.${system};
    user = "tenzyu";
    home = host.config.local.profiles.${user};
  in {
    packages = lib.optionalAttrs (system == "x86_64-linux") {
      neko7-t3-runtime = let
        t3code = import ../features/agent-harness/_t3 {
          t3code = inputs.llm-agents.packages.${system}.t3code.override {providerPackages = [];};
        };
      in
        pkgs.buildEnv {
          name = "neko7-t3-runtime";
          paths =
            [t3code home.local.antigravity.package]
            ++ lib.optional (home.local.ai.tools.harness != null) home.local.ai.tools.harness
            ++ [pkgs.git pkgs.gh config.packages.direnv pkgs.coreutils pkgs.bash];
          pathsToLink = ["/bin"];
          passthru.info = {
            inherit (t3code) version;
            inherit (endpoint) port url;
          };
        };
    };
  };
}
