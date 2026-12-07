{...}: {
  flake.modules.homeManager.zex = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.zex.enable {
      home.packages = [pkgs.zex];
    };
  };
}
