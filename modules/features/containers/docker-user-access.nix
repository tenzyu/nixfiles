{
  flake.modules.nixos.docker-user-access = {
    config,
    helpers,
    lib,
    ...
  }: {
    config.users.users =
      helpers.mapUsersWithFeature "docker-user-access" config
      (_: _: {
        extraGroups = lib.mkAfter ["docker"];
      });
  };

  flake.modules.homeManager.docker-user-access = {};
}
