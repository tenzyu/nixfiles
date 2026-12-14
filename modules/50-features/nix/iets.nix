{inputs, ...}: {
  flake.modules.nixos.iets = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.iets.enable {
      # Explicit client, not a replacement for nix.package or its daemon.
      environment.systemPackages = [inputs.iets.packages.${pkgs.stdenv.hostPlatform.system}.default];
    };
  };
}
