{
  config,
  lib,
  osConfig,
  pkgs,
  ...
}: let
  inherit (lib) mkOption types;
  inherit (config) home xdg;
  session = import ./session.nix {inherit lib;};
  unitValue = types.oneOf [types.bool types.int types.str (types.listOf types.str)];
  section = types.attrsOf unitValue;
  unit = options:
    mkOption {
      type = types.attrsOf (types.submodule {
        options =
          options
          // {
            Unit = mkOption {
              type = section;
              default = {};
            };
            Install = mkOption {
              type = types.submodule {
                options.WantedBy = mkOption {
                  type = types.listOf types.str;
                  default = [];
                };
              };
              default = {};
            };
          };
      });
      default = {};
    };
in {
  options = {
    assertions = mkOption {
      type = types.listOf (types.submodule {
        options = {
          assertion = mkOption {type = types.bool;};
          message = mkOption {type = types.str;};
        };
      });
      default = [];
    };
    home = {
      username = mkOption {type = types.str;};
      homeDirectory = mkOption {type = types.str;};
      packages = mkOption {
        type = types.listOf types.package;
        default = [];
        description = ''
          Configured keys follow lib.getName, with a suffix for outputs other
          than out (for example zlib.dev). Repeated paths may share a key.
          To distinguish variants, set passthru.nixfiles = { feature = "git"; key = "delta"; }
          for the exact key git.delta. Merge this tag into existing passthru
          with overrideAttrs so later overrides and priority changes retain it.
        '';
      };
      sessionVariables = mkOption {
        type = types.attrsOf (types.nullOr (types.oneOf [types.str types.int types.bool]));
        default = {};
      };
      sessionPath = mkOption {
        type = types.listOf types.str;
        default = [];
      };
      profileStateDirectory = mkOption {
        type = types.str;
        readOnly = true;
        default = "${home.homeDirectory}/.local/state/nixfiles-profile";
        description = "Location of the profile link ownership journal.";
      };
      profileDirectory = mkOption {
        type = types.str;
        readOnly = true;
        default = "/etc/profiles/per-user/${home.username}";
      };
      profilePackage = mkOption {
        type = types.package;
        readOnly = true;
        default = pkgs.buildEnv {
          name = "nixfiles-profile-${home.username}";
          paths = home.packages;
          extraOutputsToInstall = ["man"];
          postBuild = lib.optionalString xdg.mime.enable ''
            if [[ -d "$out/share/mime/packages" && -w "$out/share/mime" ]]; then
              XDG_DATA_DIRS="$out/share" PKGSYSTEM_ENABLE_FSYNC=0 ${lib.getExe' pkgs.shared-mime-info "update-mime-database"} "$out/share/mime"
            fi
            if [[ -w "$out/share/applications" ]]; then
              ${lib.getExe' pkgs.desktop-file-utils "update-desktop-database"} "$out/share/applications"
            fi
          '';
        };
      };
      sessionScript = mkOption {
        type = types.lines;
        readOnly = true;
        default = session.shell home;
      };
    };
    systemd.user = {
      sessionVariables = mkOption {
        type = types.attrsOf (types.nullOr (types.oneOf [types.str types.int types.bool]));
        default = {};
      };
      services = unit {
        Service = mkOption {
          type = types.submodule {
            freeformType = section;
            options = lib.genAttrs ["Environment" "ExecStart" "ExecStartPost"] (_:
              mkOption {
                type = types.coercedTo types.str lib.singleton (types.listOf types.str);
                default = [];
              });
          };
          default = {};
        };
      };
      timers = unit {
        Timer = mkOption {
          type = section;
          default = {};
        };
      };
    };
  };

  config = let
    locale = "${osConfig.i18n.glibcLocales}/lib/locale/locale-archive";
  in {
    home.sessionVariables = {
      XDG_CONFIG_HOME = lib.mkDefault xdg.configHome;
      XDG_CACHE_HOME = lib.mkDefault xdg.cacheHome;
      XDG_DATA_HOME = lib.mkDefault xdg.dataHome;
      XDG_STATE_HOME = lib.mkDefault xdg.stateHome;
      XDG_BIN_HOME = lib.mkDefault xdg.binHome;
      LOCALE_ARCHIVE_2_27 = lib.mkDefault locale;
    };
    systemd.user.sessionVariables.LOCALE_ARCHIVE_2_27 = lib.mkDefault locale;
  };
}
