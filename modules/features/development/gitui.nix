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
    homeWith,
    pkgs,
    ...
  }: {
    packages.gitui = pkgs.gitui;
    frameworkSuites.configurations.testGituiAlias = let
      alias = enabled:
        (homeWith adapterFixture.active "alice" {
          local.features = {
            zsh.enable = true;
            git-tools.enable = true;
            gitui.enable = enabled;
          };
        }).programs.zsh.shellAliases.lg;
    in {
      expr = [(alias true) (alias false)];
      expected = ["gitui" "lazygit"];
    };
  };
}
