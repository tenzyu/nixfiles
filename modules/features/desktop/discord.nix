{
  flake.local.featurePolicies.discord.unfree = [
    "discord"
    "discord-unwrapped"
  ];

  flake.modules.homeManager.discord = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.discord.enable {
      home.packages = [pkgs.discord];
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.discord = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "discord" config (_: _: {
        directories = [".config/discord" ".config/Discord Key Storage"];
      });
    };
  };
}
