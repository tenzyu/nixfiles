{self, ...}: {
  flake.modules.homeManager.quiet-md = {config, lib, pkgs, ...}: {
    config = lib.mkIf config.local.features.quiet-md.enable {
      home.packages = [self.packages.${pkgs.stdenv.hostPlatform.system}.quiet-md];
    };
  };
}
