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
    adapterFixture,
    config,
    pkgs,
    ...
  }: let
    custom = adapterFixture.standaloneWith {
      local.features.starship.enable = true;
      programs.starship.settings.add_newline = false;
    };
  in {
    packages.starship-plain = pkgs.starship;
    checks.starship = pkgs.runCommand "starship-palette" {} ''
      export HOME="$TMPDIR"
      ${config.packages.starship}/bin/starship print-config > config
      grep -Fx 'palette = "catppuccin_mocha"' config
      grep -Fx '[palettes.catppuccin_mocha]' config
      ${custom.programs.starship.package}/bin/starship print-config | grep -Fx 'add_newline = false'
      touch "$out"
    '';
  };

  flake.modules.homeManager.starship = {
    config,
    lib,
    pkgs,
    ...
  }: let
    apps = self.packages.${pkgs.stdenv.hostPlatform.system};
    cfg = config.programs.starship;
    package =
      if cfg.settings == {}
      then apps.starship-plain
      else if cfg.settings == apps.starship.configuration.settings
      then apps.starship
      else
        self.wrappers.starship.wrap {
          inherit pkgs;
          settings = lib.mkForce cfg.settings;
        };
  in {
    config = lib.mkIf config.local.features.starship.enable {
      programs.starship = {
        enable = true;
        inherit package;
      };
      home.file.${cfg.configPath} = lib.mkIf (cfg.settings != {}) {enable = false;};
    };
  };
}
