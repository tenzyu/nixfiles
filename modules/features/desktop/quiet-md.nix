{...}: {
  flake.modules.homeManager.quiet-md = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.quiet-md.enable {
      home.packages = [pkgs.quiet-md];
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.quiet-md = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "quiet-md" config (_: _: {
        directories = [".local/share/quiet-md"];
      });
    };
  };
}
