{
  flake.modules.homeManager.gitui = {
    config,
    lib,
    pkgs,
    ...
  }: {
    config = lib.mkIf config.local.features.gitui.enable {
      home.packages = [pkgs.gitui];
      programs.zsh.shellAliases.lg = lib.mkIf (config.local.features.zsh.enable or false) "gitui";
    };
  };

  perSystem = {adapterFixture, ...}: {
    frameworkSuites.configurations.testGituiAlias = let
      home =
        (adapterFixture.active.extendModules {
          modules = [
            {
              home-manager.users.alice.local.features = {
                zsh.enable = true;
                gitui.enable = true;
              };
            }
          ];
        }).config.home-manager.users.alice;
    in {
      expr = home.programs.zsh.shellAliases.lg;
      expected = "gitui";
    };
  };
}
