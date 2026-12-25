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
      home.packages = [(pkgs.discord.override {inherit (pkgs.unstable.discord) source;})];
    };
  };
}
