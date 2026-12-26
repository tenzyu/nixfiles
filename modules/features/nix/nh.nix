{
  flake.modules.homeManager.nh = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.nh.enable {
      home.packages = [pkgs.nh pkgs.just pkgs.operator-rom];
      home.sessionVariables = lib.mkIf (config.local.context.flakePath != null) {
        NH_OS_FLAKE = config.local.context.flakePath;
      };
    };
  };

  perSystem = {
    leafFixture,
    adapterFixture,
    ...
  }: let
    inherit (adapterFixture) active embedded standaloneWith;
    standalone = standaloneWith {local.features.nh.enable = true;};
  in {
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
    frameworkSuites.leaf.nh = let
      inherit (leafFixture) hm has offPkg;
      homeOn = hm ["nh"] {local.context.flakePath = "/fixture/repo";};
      nhNoPath = hm ["nh"] {};
      onPkg = name: has name homeOn.home.packages;
    in {
      expr = {
        on = onPkg "nh";
        off = offPkg "nh";
        path = homeOn.home.sessionVariables.NH_OS_FLAKE;
        absent = !(nhNoPath.home.sessionVariables ? NH_OS_FLAKE);
      };
      expected = {
        absent = true;
        off = true;
        on = true;
        path = "/fixture/repo";
      };
    };
  };
}
