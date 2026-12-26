{
  flake.modules.homeManager.zoxide = {
    config,
    lib,
    ...
  }: {
    config = lib.mkIf config.local.features.zoxide.enable {
      programs.zoxide = {
        enable = true;
      };
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.zoxide = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "zoxide" config (_: _: {
        directories = [".local/share/zoxide"];
      });
    };
  };
}
