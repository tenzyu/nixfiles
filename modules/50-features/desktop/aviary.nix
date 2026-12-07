{self, ...}: {
  flake.modules.nixos.aviary = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.aviary.enable {
      nix.settings = import ../../../pkgs/aviary/cache.nix;
    };
  };
  flake.modules.homeManager.aviary = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.aviary.enable {
      home.packages = [self.packages.${pkgs.stdenv.hostPlatform.system}.aviary];
    };
  };
}
