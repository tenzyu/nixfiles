{
  config,
  self,
  ...
}: let
  inherit (config.local.compute) host identity network;
  spec = (import ../features/game-servers/_specs.nix identity.deploymentPrefix network.links).minecraft;
in {
  perSystem = {
    system,
    lib,
    ...
  }: {
    packages = lib.optionalAttrs (system == "x86_64-linux") {
      "${identity.deploymentPrefix}-minecraft-system" =
        self.nixosConfigurations.${host}.config.containers.${spec.containerName}.config.system.build.toplevel;
    };
  };
}
