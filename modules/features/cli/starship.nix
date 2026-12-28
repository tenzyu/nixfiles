{self, ...}: {
  flake.wrappers.starship = {
    wlib,
    config,
    lib,
    pkgs,
    ...
  }: {
    imports = [wlib.wrapperModules.starship];
    options.flavor = lib.mkOption {
      type = lib.types.str;
      default = "mocha";
    };
    config.settings =
      {
        format = "$all";
        palette = "catppuccin_${config.flavor}";
      }
      // lib.importTOML "${(self.lib.catppuccinSources pkgs).starship}/${config.flavor}.toml";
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
    theme = config.catppuccin.starship;
    wrapper = self.wrappers.starship;
    themed = helpers.featureEnabled "catppuccin" config.local.features && config.catppuccin.enable && theme.enable;
    package =
      if !themed
      then apps.starship-plain
      else if theme.flavor == wrapper.flavor
      then apps.starship
      else
        wrapper.wrap {
          inherit pkgs;
          inherit (theme) flavor;
        };
  in {
    config = lib.mkIf config.local.features.starship.enable {
      programs.starship = {
        enable = true;
        inherit package;
        settings = lib.mkForce {};
      };
    };
  };
}
