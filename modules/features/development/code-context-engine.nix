{...}: {
  flake.modules.homeManager.code-context-engine = {
    config,
    lib,
    pkgs,
    ...
  }: {
    home.packages = lib.optional config.local.features.code-context-engine.enable pkgs.code-context-engine;
  };
}
