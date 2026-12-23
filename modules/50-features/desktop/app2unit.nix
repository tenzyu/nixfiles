{
  flake.modules.homeManager.app2unit = {
    config,
    lib,
    pkgs,
    ...
  }: let
    slice = "app.slice";
    enabled = config.local.features.app2unit.enable;
  in {
    options.local.app2unit.scope = lib.mkOption {
      type = lib.types.submodule {
        options = {
          slice = lib.mkOption {type = lib.types.str;};
          argv = lib.mkOption {type = lib.types.listOf lib.types.str;};
        };
      };
      readOnly = true;
      default = {
        inherit slice;
        argv = lib.optionals enabled [(lib.getExe pkgs.app2unit) "-t" "scope" "-s" slice "-C" "--"];
      };
      description = "Derived launch argv and managed application slice; not an independent selection.";
    };
    config = lib.mkIf enabled {
      home.packages = [pkgs.app2unit];
    };
  };
}
