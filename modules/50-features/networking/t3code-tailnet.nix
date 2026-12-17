{config, ...}: let
  route = config.networking.hosts.neko7.tailnetHttpsRoutes.t3code;
in {
  flake.modules.nixos.t3code-tailnet = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.t3code-tailnet.enable {
      systemd.services.t3code-tailnet = import ./_internal/serve.nix {
        inherit config pkgs route;
        label = "T3 Code";
      };
    };
  };
}
