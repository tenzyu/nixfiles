{self, ...}: {
  flake.modules.user.firefox = {
    config,
    helpers,
    lib,
    pkgs,
    ...
  }: let
    cfg = config.local.firefox;
    directory = "mozilla/firefox";
    profile = "${directory}/default";
    color = config.local.catppuccin.firefox.profiles.default;
    themed = helpers.featureEnabled "catppuccin" config.local.features && config.local.catppuccin.enable && color.enable;
    themes = builtins.fromJSON (builtins.readFile "${(self.lib.catppuccinSources pkgs).firefox}/themes.json");
    preferences =
      lib.optionalAttrs themed {"extensions.webextensions.ExtensionStorageIDB.enabled" = false;}
      // cfg.settings;
  in {
    options.local.firefox = {
      package = lib.mkPackageOption pkgs "firefox" {};
      configPath = lib.mkOption {
        type = lib.types.str;
        readOnly = true;
        default = "${config.xdg.configHome}/${directory}";
        description = "Firefox application data directory.";
      };
      policies = lib.mkOption {
        type = (pkgs.formats.json {}).type;
        default = {};
        description = "Firefox enterprise policies.";
      };
      settings = lib.mkOption {
        type = lib.types.attrsOf (lib.types.oneOf [lib.types.bool lib.types.int lib.types.str]);
        default = {};
        description = "Firefox preferences written to the default profile's user.js.";
      };
      nativeMessagingHosts = lib.mkOption {
        type = lib.types.listOf lib.types.package;
        default = [];
        description = "Packages providing Firefox native messaging hosts.";
      };
    };

    config = lib.mkIf config.local.features.firefox.enable {
      home.packages = [
        (cfg.package.override (old: {
          cfg = old.cfg or {};
          appDataDir = cfg.configPath;
          extraPolicies = (old.extraPolicies or {}) // cfg.policies;
          nativeMessagingHosts = (old.nativeMessagingHosts or []) ++ cfg.nativeMessagingHosts;
        }))
      ];

      xdg.mimeApps = {
        enable = lib.mkDefault true;
        defaultApplications = lib.genAttrs [
          "application/xhtml+xml"
          "text/html"
          "x-scheme-handler/http"
          "x-scheme-handler/https"
        ] (_: lib.mkDefault ["firefox.desktop"]);
      };

      local.firefox.settings = {
        "accessibility.force_disabled" = 1;
        "browser.pocket.enabled" = false;
        "browser.sessionstore.idleDelay" = 60000;
        "browser.sessionstore.interval" = 60000;
        "browser.tabs.unloadOnLowMemory" = true;
        "extensions.pocket.enabled" = false;
      };

      xdg.configFile = {
        "${directory}/profiles.ini".text = lib.generators.toINI {} {
          General = {
            StartWithLastProfile = 1;
            Version = 2;
          };
          Profile0 = {
            Name = "default";
            Path = "default";
            IsRelative = 1;
            Default = 1;
          };
        };
        "${profile}/user.js".text = lib.concatStrings (lib.mapAttrsToList (name: value: ''
            user_pref(${builtins.toJSON name}, ${builtins.toJSON value});
          '')
          preferences);
        "${profile}/browser-extension-data/FirefoxColor@mozilla.com/storage.js" = lib.mkIf themed {
          text = builtins.toJSON {
            firstRunDone = true;
            theme = themes.${color.flavor}.${color.accent};
          };
        };
      };
    };
  };

  flake.modules.nixos._home-state = {
    config,
    helpers,
    ...
  }: {
    preservation.preserveAt.firefox = {
      persistentStoragePath = "/persist";
      users = helpers.mapUsersWithFeature "firefox" config (_: _: {
        directories = [".config/mozilla/firefox"];
      });
    };
  };
}
