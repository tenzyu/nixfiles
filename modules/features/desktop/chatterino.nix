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

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.chatterino = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "chatterino" config (_: _: {
        directories = [".local/share/chatterino"];
      });
    };
  };
}
