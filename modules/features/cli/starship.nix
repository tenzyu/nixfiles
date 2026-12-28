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

  perSystem = {
    config,
    pkgs,
    ...
  }: {
    packages.starship-plain = pkgs.starship;
    checks.starship = pkgs.runCommand "starship-palette" {} ''
      export HOME="$TMPDIR"
      ${config.packages.starship}/bin/starship print-config > config
      grep -Fx 'palette = "catppuccin_mocha"' config
      grep -Fx '[palettes.catppuccin_mocha]' config
      touch "$out"
    '';
  };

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
