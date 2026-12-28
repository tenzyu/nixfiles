{self, ...}: {
  flake.wrappers.btop-plain = {wlib, ...}: {
    imports = [wlib.wrapperModules.btop];
    settings = {
      vim_keys = true;
      proc_sorting = "memory";
    };
  };

  flake.wrappers.btop = {pkgs, ...}: {
    imports = [self.wrapperModules.btop-plain];
    settings.color_theme = "catppuccin_mocha";
    themes.catppuccin_mocha = "${(self.lib.catppuccinSources pkgs).btop}/catppuccin_mocha.theme";
  };

  flake.modules.homeManager.btop = {
    config,
    lib,
    pkgs,
    helpers,
    ...
  }: let
    apps = self.packages.${pkgs.stdenv.hostPlatform.system};
    themed = helpers.featureEnabled "catppuccin" config.local.features;
  in {
    config = lib.mkIf config.local.features.btop.enable {
      home.packages = [
        (
          if themed
          then apps.btop
          else apps.btop-plain
        )
      ];
    };
  };
}
