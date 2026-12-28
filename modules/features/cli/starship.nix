{self, ...}: {
  flake.wrappers.starship = {
    wlib,
    lib,
    pkgs,
    ...
  }: {
    imports = [wlib.wrapperModules.starship];
    settings =
      {
        format = "$all";
        palette = "catppuccin_mocha";
      }
      // lib.importTOML "${(self.lib.catppuccinSources pkgs).starship}/mocha.toml";
  };

  perSystem = {pkgs, ...}: {packages.starship-plain = pkgs.starship;};

  flake.modules.homeManager.starship = {
    config,
    lib,
    pkgs,
    helpers,
    ...
  }: let
    apps = self.packages.${pkgs.stdenv.hostPlatform.system};
    themed = helpers.featureEnabled "catppuccin" config.local.features;
  in {
    config = lib.mkIf config.local.features.starship.enable {
      catppuccin.starship.enable = false;
      programs.starship = {
        enable = true;
        package =
          if themed
          then apps.starship
          else apps.starship-plain;
      };
    };
  };
}
