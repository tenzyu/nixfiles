{
  config,
  lib,
  pkgs,
  ...
}: let
  inherit (lib) mkOption types;
  inherit (config) home xdg;
  dirs = xdg.userDirs;
  mime = xdg.mimeApps;
  directoryNames = {
    desktop = "DESKTOP";
    documents = "DOCUMENTS";
    download = "DOWNLOAD";
    music = "MUSIC";
    pictures = "PICTURES";
    publicShare = "PUBLICSHARE";
    templates = "TEMPLATES";
    videos = "VIDEOS";
  };
  ini = lib.generators.toINI {
    mkKeyValue = name: value: "${name}=${value}";
  };
  associations = lib.filterAttrs (_: entries: entries != []);
  mimeList = lib.mapAttrs (_: apps: lib.concatMapStrings (app: app + ";") apps);
  mimeDirectories = pkgs.runCommand "nixfiles-mime-directories" {} ''
    mkdir -p "$out/share/applications" "$out/share/mime/packages"
  '';
in {
  options.xdg = {
    configHome = mkOption {
      type = types.str;
      default = "${home.homeDirectory}/.config";
    };
    cacheHome = mkOption {
      type = types.str;
      default = "${home.homeDirectory}/.cache";
    };
    dataHome = mkOption {
      type = types.str;
      default = "${home.homeDirectory}/.local/share";
    };
    stateHome = mkOption {
      type = types.str;
      default = "${home.homeDirectory}/.local/state";
    };
    userDirs =
      {
        enable = lib.mkEnableOption "XDG user directory declarations";
        createDirectories = lib.mkEnableOption "creation of selected XDG user directories";
      }
      // lib.mapAttrs (_: _:
        mkOption {
          type = types.nullOr types.str;
          default = null;
        })
      directoryNames;
    binHome = mkOption {
      type = types.str;
      default = "${home.homeDirectory}/.local/bin";
    };
    mime.enable = mkOption {
      type = types.bool;
      default = true;
      description = "Compile the profile MIME and desktop databases.";
    };
    mimeApps =
      {
        enable = lib.mkEnableOption "the profile MIME associations";
      }
      // lib.genAttrs ["defaultApplications" "associationsAdded" "associationsRemoved"] (_:
        mkOption {
          type = types.attrsOf (types.listOf types.str);
          default = {};
        });
    desktopEntries = mkOption {
      default = {};
      type = types.attrsOf (types.submodule {
        options =
          {
            name = mkOption {type = types.str;};
            exec = mkOption {type = types.str;};
            terminal = mkOption {
              type = types.bool;
              default = false;
            };
          }
          // lib.genAttrs ["comment" "genericName" "icon"] (_:
            mkOption {
              type = types.nullOr types.str;
              default = null;
            })
          // lib.genAttrs ["categories" "mimeType"] (_:
            mkOption {
              type = types.listOf types.str;
              default = [];
            });
      });
    };
  };

  config = lib.mkMerge [
    (lib.mkIf xdg.mime.enable {
      home.packages = [pkgs.shared-mime-info mimeDirectories];
    })
    (lib.mkIf dirs.enable {
      home.packages = [pkgs.xdg-user-dirs];
      xdg.configFile."user-dirs.dirs".text =
        lib.concatStringsSep "\n" (lib.mapAttrsToList (name: key: let
            path = dirs.${name};
            relative = lib.removePrefix "${home.homeDirectory}/" path;
            value =
              if path == null || path == home.homeDirectory
              then "$HOME/"
              else if lib.hasPrefix "${home.homeDirectory}/" path
              then "$HOME/" + lib.escape ["\\" "\"" "$" "`"] relative
              else lib.escape ["\\" "\"" "$" "`"] path;
          in ''XDG_${key}_DIR="${value}"'')
          directoryNames)
        + "\n";
      xdg.configFile."user-dirs.conf".text = "enabled=False\n";
    })
    (lib.mkIf mime.enable {
      xdg.configFile."mimeapps.list".text = ini (lib.mapAttrs (_: mimeList) (lib.filterAttrs (_: apps: apps != {}) {
        "Default Applications" = associations mime.defaultApplications;
        "Added Associations" = associations mime.associationsAdded;
        "Removed Associations" = associations mime.associationsRemoved;
      }));
      xdg.dataFile."applications/mimeapps.list".source = config.xdg.configFile."mimeapps.list".source;
    })
    {
      home.packages =
        lib.mapAttrsToList (name: entry:
          pkgs.makeDesktopItem (
            {
              inherit name;
              desktopName = entry.name;
              inherit (entry) exec terminal categories;
              mimeTypes = entry.mimeType;
            }
            // lib.optionalAttrs (entry.comment != null) {inherit (entry) comment;}
            // lib.optionalAttrs (entry.genericName != null) {inherit (entry) genericName;}
            // lib.optionalAttrs (entry.icon != null) {inherit (entry) icon;}
          ))
        xdg.desktopEntries;
    }
  ];
}
