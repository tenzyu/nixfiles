{
  inputs,
  self,
  ...
}: {
  perSystem = {
    pkgs,
    lib,
    ...
  }: {
    wrappers.packages.rofi = !lib.meta.availableOn pkgs.stdenv.hostPlatform pkgs.rofi;
  };

  flake.wrappers.rofi = {
    config,
    lib,
    pkgs,
    wlib,
    ...
  }: let
    themes = inputs.catppuccin.packages.${pkgs.stdenv.hostPlatform.system}.rofi;
  in {
    imports = [wlib.wrapperModules.rofi];
    options.flavor = lib.mkOption {
      type = lib.types.str;
      default = "mocha";
    };
    config = {
      wrapperImplementation = lib.mkDefault "binary";
      settings = {};
      theme = {
        "@theme" = "${themes}/catppuccin-default.rasi";
        "@import" = "${themes}/themes/catppuccin-${config.flavor}.rasi";
      };
    };
  };

  flake.modules.user.rofi = {
    config,
    helpers,
    lib,
    pkgs,
    ...
  }: let
    inherit (config.local) features;
    theme = config.local.catppuccin.rofi;
  in {
    options.local.rofi.package = lib.mkOption {
      type = lib.types.package;
      default =
        if !(helpers.featureEnabled "catppuccin" features && config.local.catppuccin.enable && theme.enable)
        then pkgs.rofi
        else if theme.flavor == self.wrappers.rofi.flavor
        then self.packages.${pkgs.stdenv.hostPlatform.system}.rofi
        else
          self.wrappers.rofi.wrap {
            inherit pkgs;
            inherit (theme) flavor;
          };
      description = "Rofi used by the user profile, launchers and pickers.";
    };
    config = lib.mkIf features.rofi.enable {
      home.packages = [config.local.rofi.package];
    };
  };
}
