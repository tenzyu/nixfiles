{
  flake.modules.homeManager.git-tools = {
    config,
    lib,
    pkgs,
    helpers,
    ...
  }: let
    useLazygit = !(helpers.featureEnabled "gitui" config.local.features);
  in {
    config = lib.mkIf config.local.features.git-tools.enable {
      home.packages = [pkgs.gh] ++ lib.optional useLazygit pkgs.lazygit;
      programs.zsh.shellAliases.lg = lib.mkIf (useLazygit && (helpers.featureEnabled "zsh" config.local.features)) "lazygit";
    };
  };
}
