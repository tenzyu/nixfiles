{self, ...}: {
  flake.modules.homeManager.gitui = {
    config,
    lib,
    pkgs,
    helpers,
    ...
  }: {
    config = lib.mkIf config.local.features.gitui.enable {
      home.packages = [self.packages.${pkgs.stdenv.hostPlatform.system}.gitui];
      programs.zsh.shellAliases.lg = lib.mkIf (helpers.featureEnabled "zsh" config.local.features) "gitui";
    };
  };

  perSystem = {
    adapterFixture,
    pkgs,
    ...
  }: {
    packages.gitui = pkgs.gitui;
    frameworkSuites.configurations.testGituiAlias = let
      alias = enabled:
        (adapterFixture.active.extendModules {
          modules = [
            {
              home-manager.users.alice.local.features = {
                zsh.enable = true;
                git-tools.enable = true;
                gitui.enable = enabled;
              };
            }
          ];
        }).config.home-manager.users.alice.programs.zsh.shellAliases.lg;
    in {
      expr = [(alias true) (alias false)];
      expected = ["gitui" "lazygit"];
    };
  };
}
