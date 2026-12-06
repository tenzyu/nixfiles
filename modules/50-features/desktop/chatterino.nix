{
  flake.modules.homeManager.chatterino = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.chatterino.enable {
      home.packages = [pkgs.chatterino2];
    };
  };
}
