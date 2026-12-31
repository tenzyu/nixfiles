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
    capabilities = {
      cce = home.local.features.code-context-engine.enable;
      graphify = home.local.features.graphify.enable;
      rtk = home.local.features.rtk.enable;
      headroom = home.systemd.user.services ? headroom;
    };
  in {
    packages = lib.optionalAttrs (system == "x86_64-linux") {
      neko7-t3-runtime = let
        antigravity = import ../../../features/development/t3code/_antigravity.nix {
          inherit pkgs lib capabilities;
          agents = inputs.llm-agents.packages.${system};
          inherit (computeNetwork.endpoints) headroom;
        };
        t3code = pkgs.t3code.override {
          enableCodex = false;
          enableOpencode = false;
        };
      in
        pkgs.buildEnv {
          name = "neko7-t3-runtime";
          paths = [t3code antigravity pkgs.git pkgs.gh config.packages.direnv pkgs.coreutils pkgs.bash];
          pathsToLink = ["/bin"];
          passthru.info = {
            inherit (t3code) version;
            inherit (endpoint) port url;
          };
        };
    };
  };
}
