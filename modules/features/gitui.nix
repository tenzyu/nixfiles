{self, ...}: {
  flake.modules.user.gitui = {
    config,
    lib,
    pkgs,
    helpers,
    ...
  }: {
    config = lib.mkIf config.local.features.gitui.enable {
      home.packages = [self.packages.${pkgs.stdenv.hostPlatform.system}.gitui];
      local.zsh.shellAliases.lg = lib.mkIf (helpers.featureEnabled "zsh" config.local.features) "gitui";
    };
  };

  perSystem = {
    config,
    pkgs,
    ...
  }: let
    homeWith = config.frameworkTesting.homeWith;
    adapterFixture = config.frameworkTesting.adapterFixture;
  in {
    packages.gitui = pkgs.gitui;
    frameworkSuites.configurations.testGituiAlias = let
      alias = enabled:
        (homeWith adapterFixture.active "alice" {
          local.features = {
            zsh.enable = true;
            git-tools.enable = true;
            gitui.enable = enabled;
          };
        }).local.zsh.shellAliases.lg;
    in {
      expr = [(alias true) (alias false)];
      expected = ["gitui" "lazygit"];
    };
  };
}
