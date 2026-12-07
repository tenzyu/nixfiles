{self, ...}: {
  flake.modules.homeManager.zex = {config, lib, pkgs, ...}: {
    config = lib.mkIf config.local.features.zex.enable {
      home.packages = [self.packages.${pkgs.stdenv.hostPlatform.system}.zex];
    };
  };
}
