{self, ...}: {
  flake.modules.homeManager.nh = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.nh.enable {
      home.packages = [self.packages.${pkgs.stdenv.hostPlatform.system}.nh pkgs.just pkgs.operator-rom];
      home.sessionVariables = lib.mkIf (config.local.context.flakePath != null) {
        NH_OS_FLAKE = config.local.context.flakePath;
      };
    };
  };

  perSystem = {
    adapterFixture,
    pkgs,
    ...
  }: let
    inherit (adapterFixture) active embedded standaloneWith;
    standalone = standaloneWith {local.features.nh.enable = true;};
  in {
    packages.nh = pkgs.nh;
    frameworkSuites.configurations.testNhFlakePathFollowsUserFeature = {
      expr = let
        withNh =
          (active.extendModules {
            modules = [{local.users.alice.features.nh.enable = true;}];
          }).config.home-manager.users.alice;
      in {
        nixToolsEnabled = withNh.local.features.nix-tools.enable;
        withNh = withNh.home.sessionVariables.NH_OS_FLAKE;
        withoutNh = embedded.home.sessionVariables ? NH_OS_FLAKE;
        withoutPath = standalone.home.sessionVariables ? NH_OS_FLAKE;
      };
      expected = {
        nixToolsEnabled = false;
        withNh = "/fixture";
        withoutNh = false;
        withoutPath = false;
      };
    };
  };
}
