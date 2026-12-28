{self, ...}: {
  flake.wrappers.yazi-plain = {wlib, ...}: {
    imports = [wlib.wrapperModules.yazi];
    settings.yazi.mgr.show_hidden = true;
  };

  flake.wrappers.yazi = {
    lib,
    pkgs,
    ...
  }: let
    sources = self.lib.catppuccinSources pkgs;
  in {
    imports = [self.wrapperModules.yazi-plain];
    constructFiles.theme.builder = lib.mkForce ''
      substitute ${sources.yazi}/mocha/catppuccin-mocha-mauve.toml "$2" \
        --replace-fail '~/.config/yazi/Catppuccin-mocha.tmTheme' "${sources.bat}/Catppuccin Mocha.tmTheme"
    '';
  };

  flake.modules.homeManager.yazi = {
    config,
    lib,
    pkgs,
    helpers,
    ...
  }: let
    apps = self.packages.${pkgs.stdenv.hostPlatform.system};
    themed = helpers.featureEnabled "catppuccin" config.local.features;
  in {
    config = lib.mkIf config.local.features.yazi.enable {
      catppuccin.yazi.enable = false;
      programs.yazi = {
        enable = true;
        enableZshIntegration = true;
        package =
          if themed
          then apps.yazi
          else apps.yazi-plain;
      };
    };
  };
}
