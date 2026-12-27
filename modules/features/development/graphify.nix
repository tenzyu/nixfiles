{...}: {
  flake.modules.homeManager.graphify = {
    config,
    lib,
    pkgs,
    ...
  }: {
    home.packages = lib.optional config.local.features.graphify.enable pkgs.graphify;
  };
}
