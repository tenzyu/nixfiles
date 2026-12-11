{...}: {
  flake.modules.homeManager.aviary = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.aviary.enable {
      home.packages = [pkgs.aviary];
    };
  };
}
