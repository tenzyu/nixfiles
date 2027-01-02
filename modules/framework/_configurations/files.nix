{
  config,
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
      options,
      ...
    }: let
      hasText = config.text != null;
      hasExplicitSource =
        options.source.isDefined
        && (!hasText || options.source.highestPrio < 1000);
    in {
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
        content = mkOption {
          internal = true;
          type = types.attrTag {
            text = mkOption {
              type = types.addCheck types.lines (_: !config.recursive);
            };
            source = mkOption {
              type = types.submodule {
                options = {
                  path = mkOption {type = types.path;};
                  recursive = mkOption {
                    type = types.bool;
                    default = false;
                  };
                };
              };
            };
          };
          description = "Normalized exclusive file content representation.";
        };
        _explicitSource = mkOption {
          internal = true;
          type = types.bool;
          readOnly = true;
          default = hasExplicitSource;
        };
      };
      config = {
        source = lib.mkIf hasText (lib.mkDefault (pkgs.writeText "profile-file" config.text));
        content = lib.mkMerge [
          (lib.mkIf hasText {text = config.text;})
          (lib.mkIf hasExplicitSource {
            source = {
              path = config.source;
              inherit (config) recursive;
            };
          })
        ];
      };
    }));
  };
  fileAssertions = scope: entries:
    lib.concatLists (lib.mapAttrsToList (name: file:
        lib.optionals file.enable [
          {
            assertion = !(file.text != null && file._explicitSource);
            message = "Profile file '${scope}.${name}' cannot set both 'text' and 'source'.";
          }
          {
            assertion = !(file.text != null && file.recursive);
            message = "Profile file '${scope}.${name}' cannot set 'recursive = true' with 'text'.";
          }
          {
            assertion = file.text != null || file._explicitSource;
            message = "Profile file '${scope}.${name}' must set either 'text' or 'source'.";
          }
        ])
      entries);
in {
  options = {
    home.file = files;
    xdg.configFile = files;
    xdg.dataFile = files;
  };
  config.assertions =
    fileAssertions "home.file" config.home.file
    ++ fileAssertions "xdg.configFile" config.xdg.configFile
    ++ fileAssertions "xdg.dataFile" config.xdg.dataFile;
}
