{
  flake.modules.homeManager.app2unit = {config, lib, pkgs, ...}: {
    config = lib.mkIf config.local.features.app2unit.enable {
      home.packages = [pkgs.app2unit];
    };
  };
}
