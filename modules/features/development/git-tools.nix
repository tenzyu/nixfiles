{
  flake.modules.homeManager.git-tools = {
    config,
    lib,
    pkgs,
    ...
  }: let
    useLazygit = !(config.local.features.gitui.enable or false);
  in {
    config = lib.mkIf config.local.features.git-tools.enable {
      home.packages = [pkgs.gh] ++ lib.optional useLazygit pkgs.lazygit;
      programs.zsh.shellAliases.lg = lib.mkIf (useLazygit && (config.local.features.zsh.enable or false)) "lazygit";
    };
  };
}
