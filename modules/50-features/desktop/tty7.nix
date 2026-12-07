{self, ...}: {
  flake.modules.homeManager.tty7 = {config, lib, pkgs, ...}: {
    config = lib.mkIf config.local.features.tty7.enable {
      home.packages = [self.packages.${pkgs.stdenv.hostPlatform.system}.tty7];
    };
  };
}
