{
  lib,
  self,
  ...
}: {
  flake.modules.nixos.networkmanager-access = {
    config,
    helpers,
    lib,
    ...
  }: {
    config.users.users =
      helpers.mapUsersWithFeature "networkmanager-access" config
      (name: _user: {
        extraGroups = lib.mkAfter ["networkmanager"];
      });
  };

  flake.modules.homeManager.networkmanager-access = {};

  perSystem.frameworkSuites.configurations.testNetworkManagerGroupIsOptIn = {
    expr = lib.mapAttrs (_: host: builtins.elem "networkmanager" host.config.users.users.tenzyu.extraGroups) self.nixosConfigurations;
    expected = lib.mapAttrs (name: _: false) self.nixosConfigurations;
  };
}
