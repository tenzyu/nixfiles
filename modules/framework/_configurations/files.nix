{
  lib,
  pkgs,
  ...
}: let
  inherit (lib) mkOption types;
  files = mkOption {
    default = {};
    type = types.attrsOf (types.submodule ({
      name,
      config,
      ...
    }: {
      options = {
        enable = mkOption {
          type = types.bool;
          default = true;
        };
        target = mkOption {
          type = types.str;
          default = name;
        };
        text = mkOption {
          type = types.nullOr types.lines;
          default = null;
        };
        source = mkOption {
          type = types.path;
          description = "Source path, derivation or absolute link destination.";
        };
        recursive = mkOption {
          type = types.bool;
          default = false;
          description = "Link the individual files of a local source directory.";
        };
      };
      config.source = lib.mkIf (config.text != null) (lib.mkDefault (pkgs.writeText "profile-file" config.text));
    }));
  };
in {
  options = {
    home.file = files;
    xdg.configFile = files;
    xdg.dataFile = files;
  };
}
